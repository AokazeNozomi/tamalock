package com.aokazenozomi.tamalock

import android.app.Activity
import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.view.WindowManager
import androidx.activity.result.ActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.OutputStream
import java.nio.file.Files
import java.text.SimpleDateFormat
import java.util.Arrays
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * Unified Android platform bridge implementing:
 * - Pigeon HostApis: [VaultEnvironmentApi], [BiometricKeystoreApi],
 *   [MediaImportApi], [SystemIntegrationApi]
 * - Pigeon FlutterApi: [NativeHostEventsApi]
 * - Event/action MethodChannels: `com.aokazenozomi.tamalock/share_target`
 *   and `com.aokazenozomi.tamalock/desktop_drop`
 */
class AndroidPlatformBridge(
    private val activity: FragmentActivity,
    private val launchers: ActivityLaunchers,
) : VaultEnvironmentApi, BiometricKeystoreApi, MediaImportApi, SystemIntegrationApi {

    interface ActivityLaunchers {
        fun launchPickVisualMedia(
            request: PickVisualMediaRequest,
            callback: (List<Uri>) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
        fun launchTakePicture(
            outputUri: Uri,
            callback: (Boolean) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
        fun launchOpenDocument(
            intent: Intent,
            callback: (ActivityResult) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
        fun launchOpenDocumentTree(
            intent: Intent,
            callback: (ActivityResult) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
        fun launchIntentSender(
            request: IntentSenderRequest,
            callback: (ActivityResult) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
        fun launchShareChooser(
            intent: Intent,
            callback: (ActivityResult) -> Unit,
            onLaunchError: (code: String, message: String) -> Unit,
        )
    }

    /**
     * Thread-safe, exactly-once [MethodChannel.Result] wrapper that marshals
     * all replies onto the Android main thread for share-target and drag-drop channels.
     */
    private class SafeResult(
        private val delegate: MethodChannel.Result,
        private val mainHandler: Handler,
    ) : MethodChannel.Result {
        private val replied = AtomicBoolean(false)

        override fun success(result: Any?) {
            if (!replied.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) {
                delegate.success(result)
            } else {
                mainHandler.post { delegate.success(result) }
            }
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            if (!replied.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) {
                delegate.error(errorCode, errorMessage, errorDetails)
            } else {
                mainHandler.post { delegate.error(errorCode, errorMessage, errorDetails) }
            }
        }

        override fun notImplemented() {
            if (!replied.compareAndSet(false, true)) return
            if (Looper.myLooper() == Looper.getMainLooper()) {
                delegate.notImplemented()
            } else {
                mainHandler.post { delegate.notImplemented() }
            }
        }
    }

    internal data class PreparedSharePayload<T>(
        val handles: ArrayList<T>,
        val mimeType: String,
        val cleanupDirs: List<File>,
    )

    internal interface SafDocument {
        val isDirectory: Boolean
        fun openOutputStream(): OutputStream?
        fun renameTo(displayName: String): Boolean
        fun delete(): Boolean
    }

    internal interface SafDirectory {
        fun findFile(displayName: String): SafDocument?
        fun createFile(mimeType: String, displayName: String): SafDocument?
    }

    private data class PreparedShare(
        val uris: ArrayList<Uri>,
        val mimeType: String,
        val cleanupDirs: List<File>,
    )

    companion object {
        const val SHARE_TARGET_CHANNEL = "com.aokazenozomi.tamalock/share_target"
        const val DESKTOP_DROP_CHANNEL = "com.aokazenozomi.tamalock/desktop_drop"

        const val PREFS_DEVICE = "tamalock_device"
        const val KEY_DEVICE_ID = "tamalock.device_id"
        const val PREFS_BOX_LABELS = "tamalock_box_labels"
        const val PREFS_APP = "tamalock_prefs"
        const val KEY_PREF_BLOCK_SCREEN_CAPTURE = "pref.blockScreenCapture"
        const val KEY_PREF_SYNCED_FOLDER_PATH = "pref.syncedFolderPath"

        private val ALLOWED_BUNDLE_SUBDIRS = setOf("items", "thumbs", "subs", "meta")
        private const val COPY_BUFFER_BYTES = 64 * 1024
        internal const val MAX_MANIFEST_BYTES = 2L * 1024L * 1024L // 2 MiB
        internal const val EXTERNAL_STORAGE_DOCUMENTS_AUTHORITY =
            "com.android.externalstorage.documents"

        private val shareCleanupExecutor: ScheduledExecutorService =
            Executors.newSingleThreadScheduledExecutor { r ->
                Thread(r, "tamalock-share-cleanup").apply { isDaemon = true }
            }

        internal fun validateAuthorizedBundleSource(roots: List<File>, sourcePath: String?): File? {
            if (sourcePath.isNullOrBlank()) return null
            val candidate = File(sourcePath)
            if (isSymlink(candidate) || !candidate.isDirectory) return null
            val canonicalCandidate = try {
                candidate.canonicalFile
            } catch (_: Exception) {
                return null
            }
            if (!canonicalCandidate.name.lowercase(Locale.US).endsWith(".tamalock")) return null
            val candidateParent = canonicalCandidate.parentFile?.toPath() ?: return null
            val inAuthorizedRoot = roots.any { root ->
                if (isSymlink(root) || !root.isDirectory) return@any false
                val canonicalRoot = try {
                    root.canonicalFile.toPath()
                } catch (_: Exception) {
                    return@any false
                }
                candidateParent == canonicalRoot
            }
            if (!inAuthorizedRoot) return null
            val manifestFile = File(canonicalCandidate, "manifest.tml")
            if (isSymlink(manifestFile) || !manifestFile.isFile) return null
            return canonicalCandidate
        }

        internal fun isSymlink(file: File): Boolean = try {
            Files.isSymbolicLink(file.toPath())
        } catch (_: Exception) {
            true
        }

        /**
         * Validates that a SAF tree URI belongs strictly to Android's primary external
         * storage DocumentsProvider (`content://com.android.externalstorage.documents/...`),
         * contains no symlinks along any path segment inside [primaryRoot], and resolves
         * canonically within [primaryRoot].
         */
        internal fun resolveValidatedPrimaryTreePath(
            scheme: String?,
            authority: String?,
            treeDocumentId: String?,
            primaryRoot: File,
        ): String? {
            if (scheme != ContentResolver.SCHEME_CONTENT) return null
            if (authority != EXTERNAL_STORAGE_DOCUMENTS_AUTHORITY) return null
            if (treeDocumentId == null || !treeDocumentId.startsWith("primary:")) return null

            val canonicalRoot = try {
                primaryRoot.canonicalFile
            } catch (_: Exception) {
                return null
            }
            if (isSymlink(canonicalRoot)) return null
            val rootPath = canonicalRoot.toPath()

            val relPath = treeDocumentId.removePrefix("primary:")
            if (relPath.contains('\u0000') || relPath.contains('\\')) return null

            val rawSegments = relPath.split('/').filter { it.isNotEmpty() }
            if (rawSegments.any { it == ".." }) return null

            var step = canonicalRoot
            for (segment in rawSegments) {
                if (segment == ".") continue
                step = File(step, segment)
                if (isSymlink(step)) return null
            }

            val candidate = if (relPath.isEmpty()) canonicalRoot else File(canonicalRoot, relPath)
            if (isSymlink(candidate)) return null

            val canonicalCandidate = try {
                candidate.canonicalFile
            } catch (_: Exception) {
                return null
            }
            if (!canonicalCandidate.toPath().startsWith(rootPath)) return null

            return canonicalCandidate.path
        }

        /**
         * Verifies that [cleanupDirPath] resolves canonically to a non-symlink
         * directory strictly inside [cacheDir] whose top-level directory name
         * under [cacheDir] begins with `tamalock_share`.
         */
        internal fun validateShareCleanupDir(cacheDir: File, cleanupDirPath: String?): File? {
            if (cleanupDirPath.isNullOrBlank()) return null
            val candidate = File(cleanupDirPath)
            if (isSymlink(candidate)) return null

            val canonicalCache = try {
                cacheDir.canonicalFile
            } catch (_: Exception) {
                return null
            }
            val canonicalCandidate = try {
                candidate.canonicalFile
            } catch (_: Exception) {
                return null
            }

            val cachePath = canonicalCache.toPath()
            val candPath = canonicalCandidate.toPath()
            if (!candPath.startsWith(cachePath) || candPath == cachePath) return null

            val rel = cachePath.relativize(candPath)
            if (rel.nameCount == 0) return null
            if (!rel.getName(0).toString().startsWith("tamalock_share")) return null

            // Reject any symlink along the raw ancestor chain between candidate and cacheDir.
            var cur: File? = candidate
            while (cur != null) {
                if (isSymlink(cur)) return null
                val curCanon = try {
                    cur.canonicalFile.toPath()
                } catch (_: Exception) {
                    return null
                }
                if (curCanon == cachePath) break
                cur = cur.parentFile
            }
            return canonicalCandidate
        }

        /**
         * Verifies that a staged share file path is a regular non-symlink file
         * strictly inside `cacheDir/tamalock_share*` with no symlink ancestors.
         */
        internal fun validateShareStagedFile(cacheDir: File, filePath: String?): File? {
            if (filePath.isNullOrBlank()) return null
            val candidate = File(filePath)
            if (isSymlink(candidate) || !candidate.isFile) return null

            val canonicalCache = try {
                cacheDir.canonicalFile
            } catch (_: Exception) {
                return null
            }
            val canonicalFile = try {
                candidate.canonicalFile
            } catch (_: Exception) {
                return null
            }

            val cachePath = canonicalCache.toPath()
            val filePathObj = canonicalFile.toPath()
            if (!filePathObj.startsWith(cachePath) || filePathObj == cachePath) return null

            val rel = cachePath.relativize(filePathObj)
            if (rel.nameCount < 2) return null
            if (!rel.getName(0).toString().startsWith("tamalock_share")) return null

            var cur: File? = candidate
            while (cur != null) {
                if (isSymlink(cur)) return null
                val curCanon = try {
                    cur.canonicalFile.toPath()
                } catch (_: Exception) {
                    return null
                }
                if (curCanon == cachePath) break
                cur = cur.parentFile
            }
            return canonicalFile
        }

        internal fun verifyWritableDirectory(dir: File): Boolean {
            if (isSymlink(dir) || !dir.exists() || !dir.isDirectory) return false
            if (!dir.canRead() || !dir.canWrite()) return false
            val probe = File(dir, ".tamalock_probe_${UUID.randomUUID().toString().take(8)}")
            return try {
                if (!probe.createNewFile()) return false
                probe.delete()
                true
            } catch (_: Exception) {
                try {
                    probe.delete()
                } catch (_: Exception) {
                }
                false
            }
        }

        internal fun deleteRecursivelyNoFollow(target: File) {
            try {
                if (!target.exists() && !isSymlink(target)) return
                if (isSymlink(target)) {
                    target.delete()
                    return
                }
                if (target.isDirectory) {
                    target.listFiles()?.forEach { child ->
                        deleteRecursivelyNoFollow(child)
                    }
                }
                target.delete()
            } catch (_: Exception) {
            }
        }

        internal fun uniqueFileInDir(dir: File, fileName: String): File {
            var candidate = File(dir, fileName)
            if (!candidate.exists()) return candidate
            val dot = fileName.lastIndexOf('.')
            val stem = if (dot > 0) fileName.substring(0, dot) else fileName
            val ext = if (dot > 0) fileName.substring(dot) else ""
            var counter = 1
            while (candidate.exists()) {
                candidate = File(dir, "${stem}_$counter$ext")
                counter++
            }
            return candidate
        }

        internal fun zeroizeDecryptedFiles(files: List<HostDecryptedFile>) {
            for (entry in files) {
                Arrays.fill(entry.bytes, 0.toByte())
            }
        }

        internal fun <T> stageDecryptedShareFiles(
            shareDir: File,
            files: List<HostDecryptedFile>,
            toHandle: (file: File, displayName: String) -> T,
        ): PreparedSharePayload<T>? {
            val handles = ArrayList<T>(files.size)
            val mimeTypes = HashSet<String>()
            var dirCreated = false
            return try {
                if (!shareDir.exists()) {
                    if (!shareDir.mkdirs()) return null
                    dirCreated = true
                } else if (!shareDir.isDirectory || isSymlink(shareDir)) {
                    return null
                }
                for (entry in files) {
                    try {
                        val safeName = MediaMetadataHelper.sanitizeFileName(entry.name.ifBlank { "file.bin" })
                        val opaqueName = MediaMetadataHelper.opaqueStagingFileName(safeName)
                        val outFile = uniqueFileInDir(shareDir, opaqueName)
                        outFile.writeBytes(entry.bytes)
                        handles.add(toHandle(outFile, safeName))
                        mimeTypes.add(MediaMetadataHelper.inferMimeType(safeName, null))
                    } finally {
                        Arrays.fill(entry.bytes, 0.toByte())
                    }
                }
                if (handles.isEmpty()) {
                    deleteRecursivelyNoFollow(shareDir)
                    null
                } else {
                    PreparedSharePayload(
                        handles = handles,
                        mimeType = if (mimeTypes.size == 1) mimeTypes.first() else "*/*",
                        cleanupDirs = listOf(shareDir),
                    )
                }
            } catch (_: Exception) {
                if (dirCreated || shareDir.isDirectory) {
                    deleteRecursivelyNoFollow(shareDir)
                }
                null
            } finally {
                zeroizeDecryptedFiles(files)
            }
        }

        /**
         * Non-destructive SAF file replacement: writes full content to a sibling
         * temp document first, then (when replacing an existing file) renames the
         * existing document to a backup sibling, renames the temp document into
         * place, and only then removes the backup. Rolls back on swap failure.
         */
        internal fun writeSafFileNonDestructively(
            dstParent: SafDirectory,
            name: String,
            mimeType: String = "application/octet-stream",
            writeContent: (OutputStream) -> Unit,
        ) {
            val existing = dstParent.findFile(name)
            if (existing != null && existing.isDirectory) {
                throw IllegalStateException("Destination $name is a directory.")
            }

            val tmpName = ".tamalock_tmp_${UUID.randomUUID().toString().replace("-", "")}"
            val tmpDoc = dstParent.createFile(mimeType, tmpName)
                ?: throw IllegalStateException("Failed to create temporary exported file for $name.")

            try {
                val out = tmpDoc.openOutputStream()
                    ?: throw IllegalStateException("Failed to open output stream for $name.")
                out.use { output ->
                    writeContent(output)
                    output.flush()
                }
            } catch (e: Exception) {
                runCatching { tmpDoc.delete() }
                throw e
            }

            if (existing == null) {
                val renamed = try {
                    tmpDoc.renameTo(name)
                } catch (e: Exception) {
                    runCatching { tmpDoc.delete() }
                    throw e
                }
                if (!renamed) {
                    runCatching { tmpDoc.delete() }
                    throw IllegalStateException("Failed to finalize exported file $name.")
                }
                return
            }

            val backupName = ".tamalock_bak_${UUID.randomUUID().toString().replace("-", "")}"
            val backedUp = try {
                existing.renameTo(backupName)
            } catch (e: Exception) {
                runCatching { tmpDoc.delete() }
                throw e
            }
            if (!backedUp) {
                runCatching { tmpDoc.delete() }
                throw IllegalStateException("Failed to back up existing exported file $name.")
            }

            val swapped = try {
                tmpDoc.renameTo(name)
            } catch (e: Exception) {
                runCatching { existing.renameTo(name) }
                runCatching { tmpDoc.delete() }
                throw e
            }
            if (!swapped) {
                runCatching { existing.renameTo(name) }
                runCatching { tmpDoc.delete() }
                throw IllegalStateException("Failed to replace existing exported file $name.")
            }
            runCatching { existing.delete() }
        }

        internal fun cleanupStaleShareDirs(cacheDir: File, noBackupFilesDir: File) {
            val cacheChildren = cacheDir.listFiles()
            if (cacheChildren != null) {
                for (child in cacheChildren) {
                    val name = child.name
                    if (name.startsWith("tamalock_share") ||
                        name.startsWith("tamalock_bundle_") ||
                        name.startsWith("tamalock_transfer_") ||
                        name.startsWith("tamalock_drag_") ||
                        name == "tamalock_camera"
                    ) {
                        deleteRecursivelyNoFollow(child)
                    }
                }
            }

            val protectedDirs = ShareReceiverActivity.protectedStagingDirPaths()
            val importStagingRoot = File(noBackupFilesDir, "import_staging")
            val stagingChildren = importStagingRoot.listFiles()
            if (stagingChildren != null) {
                for (child in stagingChildren) {
                    val canonical = try {
                        child.canonicalPath
                    } catch (_: Exception) {
                        child.absolutePath
                    }
                    if (canonical !in protectedDirs) {
                        deleteRecursivelyNoFollow(child)
                    }
                }
            }
        }

        internal fun cleanupGlobalStagingIfAllLocked(
            cacheDir: File,
            noBackupFilesDir: File,
            unlockedBoxIds: List<String> = AndroidSessionKeyHolder.listUnlockedBoxIds(),
        ): Boolean {
            if (unlockedBoxIds.isNotEmpty()) return false
            cleanupStaleShareDirs(cacheDir, noBackupFilesDir)
            return true
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    // Dedicated handler NOT cleared by detach() so post-encode seed zeroization always runs.
    private val zeroizeHandler = Handler(Looper.getMainLooper())
    private val ioExecutor: ExecutorService = Executors.newFixedThreadPool(4) { r ->
        Thread(r, "tamalock-android-io").apply { isDaemon = true }
    }

    private var attachedMessenger: BinaryMessenger? = null
    @Volatile
    private var bridgeScope: CoroutineScope? = null
    @Volatile
    private var hostEventsApi: NativeHostEventsApi? = null

    private var shareTargetChannel: MethodChannel? = null
    private var desktopDropChannel: MethodChannel? = null
    private val dragDropController = AndroidDragDropController(
        activity = activity,
        mainHandler = mainHandler,
        executeIo = { onRejected, task -> executeIo(onRejected, task) },
        deleteRecursivelyNoFollow = { file -> deleteRecursivelyNoFollow(file) },
    )

    fun attach(messenger: BinaryMessenger) {
        attachedMessenger = messenger
        bridgeScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        hostEventsApi = NativeHostEventsApi(messenger)

        VaultEnvironmentApi.setUp(messenger, this)
        BiometricKeystoreApi.setUp(messenger, this)
        MediaImportApi.setUp(messenger, this)
        SystemIntegrationApi.setUp(messenger, this)

        shareTargetChannel = MethodChannel(messenger, SHARE_TARGET_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                val safe = SafeResult(result, mainHandler)
                when (call.method) {
                    "takePendingSharedFiles" -> {
                        // Atomically drain any cold-start pending shares AND bind live
                        // delivery for subsequent warm shares once Dart is listening.
                        val pending = ShareReceiverActivity.drainPendingAndRegisterLiveDelivery { stagedFiles ->
                            mainHandler.post {
                                shareTargetChannel?.invokeMethod(
                                    "sharedFiles",
                                    mapOf("files" to stagedFiles),
                                )
                            }
                        }
                        safe.success(pending)
                    }
                    else -> safe.notImplemented()
                }
            }
        }
        val dropChannel = MethodChannel(messenger, DESKTOP_DROP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                val safe = SafeResult(result, mainHandler)
                when (call.method) {
                    "startExternalDrag" -> dragDropController.handleStartExternalDrag(call, safe)
                    else -> safe.notImplemented()
                }
            }
        }
        desktopDropChannel = dropChannel
        dragDropController.attach(dropChannel)

        // Sweep any leftover ephemeral share/bundle/import staging folders from prior crashes.
        // Pending cold-start shares remain in ShareReceiverActivity.pendingSharedFiles until Dart
        // calls takePendingSharedFiles, so protectedStagingDirPaths() preserves them here.
        val cacheDir = activity.cacheDir
        val noBackupFilesDir = activity.noBackupFilesDir
        executeIo { cleanupStaleShareDirs(cacheDir, noBackupFilesDir) }

        // Forward media remote commands to Dart via Pigeon FlutterApi.
        MediaPlaybackService.remoteCommandListener = { command, payload ->
            val positionSeconds = (payload["positionSeconds"] as? Number)?.toDouble()
            val scope = bridgeScope
            val events = hostEventsApi
            if (scope != null && events != null) {
                scope.launch {
                    try {
                        events.onRemoteCommand(command, positionSeconds)
                    } catch (_: Exception) {
                    }
                }
            }
        }
    }

    fun detach() {
        MediaPlaybackService.remoteCommandListener = null
        ShareReceiverActivity.registerLiveDelivery(null)
        dragDropController.detach()
        bridgeScope?.cancel()
        bridgeScope = null
        hostEventsApi = null
        attachedMessenger?.let { m ->
            VaultEnvironmentApi.setUp(m, null)
            BiometricKeystoreApi.setUp(m, null)
            MediaImportApi.setUp(m, null)
            SystemIntegrationApi.setUp(m, null)
        }
        attachedMessenger = null
        mainHandler.removeCallbacksAndMessages(null)
        shareTargetChannel?.setMethodCallHandler(null)
        desktopDropChannel?.setMethodCallHandler(null)
        shareTargetChannel = null
        desktopDropChannel = null
        ioExecutor.shutdown()
    }

    fun emitHingeFolded() {
        val scope = bridgeScope ?: return
        val events = hostEventsApi ?: return
        scope.launch {
            try {
                events.onHingeFolded()
            } catch (_: Exception) {
            }
        }
    }

    fun emitUnlockBoxRequested(boxId: String) {
        val scope = bridgeScope ?: return
        val events = hostEventsApi ?: return
        scope.launch {
            try {
                events.onUnlockBoxRequested(boxId)
            } catch (_: Exception) {
            }
        }
    }

    // -------------------------------------------------------------------------
    // VaultEnvironmentApi
    // -------------------------------------------------------------------------

    override suspend fun getEnvironment(): HostVaultEnvironment {
        val localBoxesDir = File(activity.noBackupFilesDir, "boxes").apply { mkdirs() }
        val devicePrefs = activity.getSharedPreferences(PREFS_DEVICE, Activity.MODE_PRIVATE)
        val deviceId = devicePrefs.getString(KEY_DEVICE_ID, null)
            ?.takeIf { it.isNotBlank() }
            ?: UUID.randomUUID().toString().lowercase().also { generated ->
                devicePrefs.edit().putString(KEY_DEVICE_ID, generated).apply()
            }

        return HostVaultEnvironment(
            biometryKind = BiometricKeyBridge.detectBiometryKind(activity),
            isICloudAvailable = false,
            localBoxesPath = localBoxesDir.absolutePath,
            icloudBoxesPath = null,
            syncedBoxesPath = null,
            deviceId = deviceId,
            cloudSyncKind = "none",
            supportsSyncedFolderConfig = true,
            supportsPhotoLibrary = true,
            supportsCamera = activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY),
            supportsDeletePhotoOriginals = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
            supportsFoldPostures = true,
            supportsScreenCaptureBlock = true,
            supportsVisionOverlay = false,
            supportsNativePageLift = false,
        )
    }

    // -------------------------------------------------------------------------
    // BiometricKeystoreApi
    // -------------------------------------------------------------------------

    override suspend fun createSeed96(account: String): ByteArray {
        if (account.isBlank()) {
            throw TamalockPigeonError("invalid_argument", "account is required.", null)
        }
        val seed = suspendCancellableCoroutine<ByteArray> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            BiometricKeyBridge.createSeed96(
                activity = activity,
                account = account,
                onSuccess = { bytes ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(bytes)
                    } else {
                        Arrays.fill(bytes, 0.toByte())
                    }
                },
                onError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        // Pigeon synchronously encodes `seed` on Dispatchers.Main before the next Looper turn.
        zeroizeHandler.post { Arrays.fill(seed, 0.toByte()) }
        return seed
    }

    override suspend fun fetchSeed96(account: String, reason: String): ByteArray {
        if (account.isBlank()) {
            throw TamalockPigeonError("biometric_key_missing", "account is required.", null)
        }
        val effectiveReason = reason.ifEmpty { "Authenticate to unlock your box." }
        val seed = suspendCancellableCoroutine<ByteArray> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            BiometricKeyBridge.fetchSeed96(
                activity = activity,
                account = account,
                reason = effectiveReason,
                onSuccess = { bytes ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(bytes)
                    } else {
                        Arrays.fill(bytes, 0.toByte())
                    }
                },
                onError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        // Pigeon synchronously encodes `seed` on Dispatchers.Main before the next Looper turn.
        zeroizeHandler.post { Arrays.fill(seed, 0.toByte()) }
        return seed
    }

    override suspend fun deleteSeed96(account: String) {
        if (account.isBlank()) return
        suspendCancellableCoroutine<Unit> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            BiometricKeyBridge.deleteSeed96Async(activity, account) {
                if (completed.compareAndSet(false, true) && cont.isActive) {
                    cont.resume(Unit)
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // SystemIntegrationApi
    // -------------------------------------------------------------------------

    override suspend fun syncDomains(boxes: List<HostBoxDomain>) {
        val parsed = boxes.map { box ->
            AndroidSessionKeyHolder.BoxMetadata(
                id = box.id,
                name = box.name.ifEmpty { "Box" },
            )
        }
        AndroidSessionKeyHolder.syncDomains(parsed)
        TamalockDocumentsProvider.notifyRootsChanged(activity)
    }

    override suspend fun listUnlockedSessionBoxIds(): List<String> =
        AndroidSessionKeyHolder.listUnlockedBoxIds()

    override suspend fun syncSessionUnlock(
        boxId: String,
        boxName: String,
        masterKeyBytes: ByteArray,
    ) {
        try {
            if (boxId.isBlank() || masterKeyBytes.size != 32) {
                throw TamalockPigeonError(
                    "invalid_argument",
                    "Valid boxId and 32-byte masterKeyBytes required.",
                    null,
                )
            }
            AndroidSessionKeyHolder.unlock(boxId, boxName.ifEmpty { "Box" }, masterKeyBytes)
            TamalockDocumentsProvider.notifyRootsChanged(activity)
        } finally {
            Arrays.fill(masterKeyBytes, 0.toByte())
        }
    }

    override suspend fun syncSessionLock(boxId: String, boxName: String) {
        if (boxId.isNotBlank()) {
            AndroidSessionKeyHolder.lock(boxId)
            dragDropController.revokeForBox(boxId)
            TamalockDocumentsProvider.notifyRootsChanged(activity)
        }
        // Only clear shared global staging when no other boxes remain unlocked
        // (and re-check on the IO thread to avoid wiping a newly unlocked box).
        if (AndroidSessionKeyHolder.listUnlockedBoxIds().isEmpty()) {
            val cacheDir = activity.cacheDir
            val noBackupFilesDir = activity.noBackupFilesDir
            executeIo { cleanupGlobalStagingIfAllLocked(cacheDir, noBackupFilesDir) }
        }
    }

    override suspend fun syncSessionLockAll(boxes: List<HostBoxDomain>) {
        AndroidSessionKeyHolder.lockAll()
        dragDropController.revokeAll()
        TamalockDocumentsProvider.notifyRootsChanged(activity)
        val cacheDir = activity.cacheDir
        val noBackupFilesDir = activity.noBackupFilesDir
        executeIo { cleanupGlobalStagingIfAllLocked(cacheDir, noBackupFilesDir) }
    }

    override suspend fun getBoxLabels(): Map<String, String> {
        val prefs = activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
        val out = LinkedHashMap<String, String>()
        for ((k, v) in prefs.all) {
            if (v is String && v.isNotEmpty()) {
                out[k.lowercase()] = v
            }
        }
        return out
    }

    override suspend fun readLegacyBoxLabelsJson(): String? = null

    override suspend fun setBoxLabel(boxId: String, name: String) {
        val normalizedId = boxId.trim().lowercase()
        if (normalizedId.isEmpty()) {
            throw TamalockPigeonError("invalid_argument", "boxId and name are required.", null)
        }
        activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
            .edit()
            .putString(normalizedId, name)
            .apply()
    }

    override suspend fun deleteBoxLabel(boxId: String) {
        val normalizedId = boxId.trim().lowercase()
        if (normalizedId.isNotEmpty()) {
            activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
                .edit()
                .remove(normalizedId)
                .apply()
        }
    }

    override suspend fun syncHostPreferences(prefs: HostSyncedPreferences) {
        val sharedPrefs = activity.getSharedPreferences(PREFS_APP, Activity.MODE_PRIVATE)
        val blockScreenCapture = prefs.blockScreenCapture
        if (blockScreenCapture != null) {
            sharedPrefs.edit().putBoolean(KEY_PREF_BLOCK_SCREEN_CAPTURE, blockScreenCapture).apply()
            applyBlockScreenCapture(blockScreenCapture)
        }
        val syncedFolderPath = prefs.syncedFolderPath
        if (syncedFolderPath != null) {
            if (syncedFolderPath.isBlank()) {
                sharedPrefs.edit().remove(KEY_PREF_SYNCED_FOLDER_PATH).apply()
                AndroidSessionKeyHolder.syncedFolderRootPath = null
            } else {
                sharedPrefs.edit().putString(KEY_PREF_SYNCED_FOLDER_PATH, syncedFolderPath).apply()
                AndroidSessionKeyHolder.syncedFolderRootPath = syncedFolderPath
            }
            TamalockDocumentsProvider.notifyRootsChanged(activity)
        }
    }

    override suspend fun setBlockScreenCapture(enabled: Boolean) {
        activity.getSharedPreferences(PREFS_APP, Activity.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_PREF_BLOCK_SCREEN_CAPTURE, enabled)
            .apply()
        applyBlockScreenCapture(enabled)
    }

    override suspend fun updateNowPlaying(metadata: HostNowPlayingMetadata) {
        MediaPlaybackService.updateNowPlaying(
            context = activity.applicationContext,
            title = metadata.title.ifEmpty { "Tamalock Audio" },
            artist = metadata.artist,
            durationSeconds = metadata.durationSeconds,
            positionSeconds = metadata.positionSeconds,
            isPlaying = metadata.isPlaying,
            playbackRate = metadata.playbackRate,
            artworkBytes = metadata.artworkBytes,
        )
    }

    override suspend fun clearNowPlaying() {
        MediaPlaybackService.clearNowPlaying(activity.applicationContext)
    }

    // -------------------------------------------------------------------------
    // MediaImportApi
    // -------------------------------------------------------------------------

    override suspend fun pickPhotos(deleteOriginals: Boolean): List<HostStagedImportFile> {
        val request = PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)
        val uris = suspendCancellableCoroutine<List<Uri>> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            launchers.launchPickVisualMedia(
                request = request,
                callback = { resultUris ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(resultUris)
                    }
                },
                onLaunchError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        if (uris.isEmpty()) return emptyList()
        return stageUrisSuspend(uris, includeAssetId = true)
    }

    override suspend fun captureFromCamera(): List<HostStagedImportFile> {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
            return emptyList()
        }
        val cameraDir = File(activity.cacheDir, "tamalock_camera").apply { mkdirs() }
        val outFile = File(cameraDir, "${UUID.randomUUID().toString().lowercase(Locale.US)}.jpg")
        val contentUri = try {
            fileProviderUri(outFile)
        } catch (e: Exception) {
            outFile.delete()
            throw TamalockPigeonError(
                "camera_unavailable",
                e.message ?: "Unable to prepare camera output.",
                null,
            )
        }

        val success = try {
            suspendCancellableCoroutine<Boolean> { cont ->
                val completed = AtomicBoolean(false)
                cont.invokeOnCancellation { completed.set(true) }
                launchers.launchTakePicture(
                    outputUri = contentUri,
                    callback = { ok ->
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resume(ok)
                        }
                    },
                    onLaunchError = { code, msg ->
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resumeWithException(TamalockPigeonError(code, msg, null))
                        }
                    },
                )
            }
        } catch (e: Exception) {
            executeIo { outFile.delete() }
            throw e
        }

        if (!success) {
            executeIo { outFile.delete() }
            return emptyList()
        }
        return stageCapturedPhotoSuspend(outFile)
    }

    override suspend fun deletePhotoAssets(assetIds: List<String>): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        if (assetIds.isEmpty()) return false

        val mediaUris = ArrayList<Uri>()
        for (raw in assetIds) {
            val uri = try {
                Uri.parse(raw)
            } catch (_: Exception) {
                continue
            }
            if (uri.scheme != "content") continue
            val resolved = try {
                if (uri.authority == MediaStore.AUTHORITY) {
                    uri
                } else {
                    MediaStore.getMediaUri(activity, uri)
                }
            } catch (_: Exception) {
                null
            }
            if (resolved != null) mediaUris.add(resolved)
        }

        if (mediaUris.isEmpty()) return false

        return try {
            val pendingIntent = MediaStore.createTrashRequest(activity.contentResolver, mediaUris, true)
            val request = IntentSenderRequest.Builder(pendingIntent.intentSender).build()
            val activityResult = suspendCancellableCoroutine<ActivityResult> { cont ->
                val completed = AtomicBoolean(false)
                cont.invokeOnCancellation { completed.set(true) }
                launchers.launchIntentSender(
                    request = request,
                    callback = { res ->
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resume(res)
                        }
                    },
                    onLaunchError = { _, _ ->
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resume(ActivityResult(Activity.RESULT_CANCELED, null))
                        }
                    },
                )
            }
            activityResult.resultCode == Activity.RESULT_OK
        } catch (_: Exception) {
            false
        }
    }

    override suspend fun pickFiles(allowMultiple: Boolean): List<HostStagedImportFile> {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val activityResult = suspendCancellableCoroutine<ActivityResult> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            launchers.launchOpenDocument(
                intent = intent,
                callback = { res ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(res)
                    }
                },
                onLaunchError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        val data = activityResult.data
        if (activityResult.resultCode != Activity.RESULT_OK || data == null) {
            return emptyList()
        }
        val uris = extractUrisFromIntent(data)
        if (uris.isEmpty()) return emptyList()
        return stageUrisSuspend(uris, includeAssetId = false)
    }

    override suspend fun readClipboardForImport(): List<HostStagedImportFile> {
        val cm = activity.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        val clip = try {
            cm?.primaryClip
        } catch (_: SecurityException) {
            null
        }
        if (clip == null || clip.itemCount == 0) {
            return emptyList()
        }
        val uris = ArrayList<Uri>()
        for (i in 0 until clip.itemCount) {
            if (uris.size >= 512) break
            // Ignore plain text clipboard items to prevent accidental password paste leaks.
            val uri = clip.getItemAt(i)?.uri ?: continue
            uris.add(uri)
        }
        if (uris.isEmpty()) return emptyList()
        return stageUrisSuspend(uris, includeAssetId = false)
    }

    override suspend fun pickBundle(): String? {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val activityResult = suspendCancellableCoroutine<ActivityResult> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            launchers.launchOpenDocumentTree(
                intent = intent,
                callback = { res ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(res)
                    }
                },
                onLaunchError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        val treeUri = activityResult.data?.data
        if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
            return null
        }

        return suspendIo(
            onRejected = {
                throw TamalockPigeonError("bundle_import_failed", "Platform bridge detached.", null)
            },
        ) {
            val parentDir = File(activity.cacheDir, "tamalock_bundle_${UUID.randomUUID()}")
            try {
                val treeDoc = DocumentFile.fromTreeUri(activity, treeUri)
                    ?: throw IllegalStateException("Unable to read selected folder.")
                val destDir = File(parentDir, "${UUID.randomUUID().toString().lowercase(Locale.US)}.tamalock")
                copyBundleFromDocumentTree(treeDoc, destDir)
                destDir.absolutePath
            } catch (e: Exception) {
                deleteRecursivelyNoFollow(parentDir)
                throw TamalockPigeonError(
                    "bundle_import_failed",
                    e.message ?: "Invalid .tamalock bundle.",
                    null,
                )
            }
        }
    }

    override suspend fun pickSyncedFolder(): String? {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
            )
        }
        val activityResult = suspendCancellableCoroutine<ActivityResult> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            launchers.launchOpenDocumentTree(
                intent = intent,
                callback = { res ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(res)
                    }
                },
                onLaunchError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        val treeUri = activityResult.data?.data
        if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
            return null
        }
        val flags = (activityResult.data?.flags ?: 0) and
            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        try {
            activity.contentResolver.takePersistableUriPermission(
                treeUri,
                if (flags != 0) flags else Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
        } catch (_: SecurityException) {
        }

        return suspendIo(
            onRejected = {
                throw TamalockPigeonError("io_unavailable", "Platform bridge detached.", null)
            },
        ) {
            val primaryPath = resolvePrimaryTreePath(treeUri)
            val candidateDir = primaryPath?.let { File(it) }
            if (candidateDir != null && verifyWritableDirectory(candidateDir)) {
                AndroidSessionKeyHolder.syncedFolderRootPath = candidateDir.absolutePath
                TamalockDocumentsProvider.notifyRootsChanged(activity)
                candidateDir.absolutePath
            } else {
                throw TamalockPigeonError(
                    "synced_folder_permission",
                    "Android Scoped Storage denied direct access to this folder. Choose an app-accessible synced folder or grant storage access.",
                    null,
                )
            }
        }
    }

    override suspend fun exportBundle(
        sourcePath: String,
        suggestedName: String,
        authorizedSyncedRoot: String?,
    ): Boolean {
        if (sourcePath.isBlank()) {
            throw TamalockPigeonError("invalid_argument", "sourcePath is required.", null)
        }
        val roots = ArrayList<File>(TamalockDocumentsProvider.searchRoots(activity))
        if (!authorizedSyncedRoot.isNullOrBlank() && !authorizedSyncedRoot.startsWith("content://")) {
            val dir = File(authorizedSyncedRoot)
            if (!isSymlink(dir) && dir.isDirectory) {
                roots.add(dir)
            }
        }
        val sourceDir = validateAuthorizedBundleSource(roots, sourcePath)
            ?: throw TamalockPigeonError(
                "invalid_argument",
                "sourcePath is not an authorized .tamalock bundle.",
                null,
            )

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        val activityResult = suspendCancellableCoroutine<ActivityResult> { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            launchers.launchOpenDocumentTree(
                intent = intent,
                callback = { res ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resume(res)
                    }
                },
                onLaunchError = { code, msg ->
                    if (completed.compareAndSet(false, true) && cont.isActive) {
                        cont.resumeWithException(TamalockPigeonError(code, msg, null))
                    }
                },
            )
        }
        val treeUri = activityResult.data?.data
        if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
            return false
        }

        return suspendIo(onRejected = { false }) {
            try {
                val parentDoc = DocumentFile.fromTreeUri(activity, treeUri)
                    ?: throw IllegalStateException("Selected destination is not writable.")
                val safeDirName = MediaMetadataHelper.sanitizeFileName(suggestedName.ifBlank { "box.tamalock" }, "box")
                    .let { if (it.endsWith(".tamalock")) it else "$it.tamalock" }
                val targetDir = parentDoc.findFile(safeDirName)
                    ?: parentDoc.createDirectory(safeDirName)
                    ?: throw IllegalStateException("Failed to create destination folder.")

                copyBundleToDocumentTree(sourceDir, targetDir)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    override suspend fun shareDecryptedFiles(files: List<HostDecryptedFile>): Boolean {
        if (files.isEmpty()) return false

        val cacheDir = activity.cacheDir
        val prepared = suspendIo<PreparedShare?>(
            onRejected = {
                zeroizeDecryptedFiles(files)
                null
            },
        ) {
            val shareDir = File(File(cacheDir, "tamalock_share"), UUID.randomUUID().toString())
            val staged = stageDecryptedShareFiles(shareDir, files) { outFile, displayName ->
                fileProviderUri(outFile, displayName = displayName)
            } ?: return@suspendIo null
            PreparedShare(
                uris = staged.handles,
                mimeType = staged.mimeType,
                cleanupDirs = staged.cleanupDirs,
            )
        } ?: return false

        return launchShareIntentSuspend(prepared)
    }

    override suspend fun shareStagedFiles(paths: List<String>, cleanupDirPath: String): Boolean {
        val prepared = suspendIo<PreparedShare?>(onRejected = { null }) {
            val cacheDir = activity.cacheDir
            val validatedCleanupDir = validateShareCleanupDir(cacheDir, cleanupDirPath)
                ?: throw TamalockPigeonError(
                    "invalid_argument",
                    "cleanupDirPath must be a non-symlink tamalock_share directory inside cacheDir.",
                    null,
                )

            if (paths.isEmpty()) {
                deleteRecursivelyNoFollow(validatedCleanupDir)
                return@suspendIo null
            }

            val cleanupDirs = listOf(validatedCleanupDir)
            val validatedCleanupPath = validatedCleanupDir.toPath()
            val uris = ArrayList<Uri>()
            val mimeTypes = HashSet<String>()

            try {
                for (path in paths) {
                    val validatedFile = validateShareStagedFile(cacheDir, path) ?: continue
                    val parentPath = validatedFile.parentFile?.toPath() ?: continue
                    if (!parentPath.startsWith(validatedCleanupPath)) continue
                    uris.add(fileProviderUri(validatedFile))
                    mimeTypes.add(MediaMetadataHelper.inferMimeType(validatedFile.name, null))
                }

                if (uris.isEmpty()) {
                    cleanupDirs.forEach { deleteRecursivelyNoFollow(it) }
                    null
                } else {
                    PreparedShare(
                        uris = uris,
                        mimeType = if (mimeTypes.size == 1) mimeTypes.first() else "*/*",
                        cleanupDirs = cleanupDirs,
                    )
                }
            } catch (_: Exception) {
                cleanupDirs.forEach { deleteRecursivelyNoFollow(it) }
                null
            }
        } ?: return false

        return launchShareIntentSuspend(prepared)
    }

    // -------------------------------------------------------------------------
    // Internal Helpers
    // -------------------------------------------------------------------------

    private fun applyBlockScreenCapture(enabled: Boolean) {
        val apply = {
            if (enabled) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            apply()
        } else {
            activity.runOnUiThread(apply)
        }
    }

    private suspend fun <T> suspendIo(
        onRejected: () -> T,
        block: () -> T,
    ): T = suspendCancellableCoroutine { cont ->
        val completed = AtomicBoolean(false)
        cont.invokeOnCancellation { completed.set(true) }
        executeIo(onRejected = {
            if (completed.compareAndSet(false, true) && cont.isActive) {
                try {
                    cont.resume(onRejected())
                } catch (t: Throwable) {
                    cont.resumeWithException(t)
                }
            }
        }) {
            try {
                val value = block()
                if (completed.compareAndSet(false, true) && cont.isActive) {
                    cont.resume(value)
                }
            } catch (t: Throwable) {
                if (completed.compareAndSet(false, true) && cont.isActive) {
                    cont.resumeWithException(t)
                }
            }
        }
    }

    private suspend fun launchShareIntentSuspend(prepared: PreparedShare): Boolean {
        val sendIntent = if (prepared.uris.size == 1) {
            Intent(Intent.ACTION_SEND).apply {
                type = prepared.mimeType
                putExtra(Intent.EXTRA_STREAM, prepared.uris.first())
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = prepared.mimeType
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, prepared.uris)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        val chooser = Intent.createChooser(sendIntent, "Share")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val dirsToClean = prepared.cleanupDirs.toList()

        return suspendCancellableCoroutine { cont ->
            val completed = AtomicBoolean(false)
            cont.invokeOnCancellation { completed.set(true) }
            val launch = Runnable {
                launchers.launchShareChooser(
                    intent = chooser,
                    callback = {
                        // Delay cleanup slightly after chooser dismisses so receiving apps finish reading the URI.
                        // Schedule on a process-scoped daemon executor capturing only List<File> so
                        // fold/rotation detach() cannot leak Activity or cancel pending cleanup.
                        shareCleanupExecutor.schedule(
                            {
                                dirsToClean.forEach { dir -> deleteRecursivelyNoFollow(dir) }
                            },
                            60L,
                            TimeUnit.SECONDS,
                        )
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resume(true)
                        }
                    },
                    onLaunchError = { code, msg ->
                        executeIo {
                            dirsToClean.forEach { dir -> deleteRecursivelyNoFollow(dir) }
                        }
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resumeWithException(TamalockPigeonError(code, msg, null))
                        }
                    },
                )
            }
            if (Looper.myLooper() == Looper.getMainLooper()) {
                launch.run()
            } else {
                mainHandler.post(launch)
            }
        }
    }

    private suspend fun stageCapturedPhotoSuspend(outFile: File): List<HostStagedImportFile> {
        val appContext = activity.applicationContext
        val stagingDir = File(
            File(appContext.noBackupFilesDir, "import_staging"),
            UUID.randomUUID().toString(),
        )
        val stagingCanonical = try {
            stagingDir.canonicalPath
        } catch (_: Exception) {
            stagingDir.absolutePath
        }
        ShareReceiverActivity.activeStagingDirs.add(stagingCanonical)

        return suspendIo(
            onRejected = {
                outFile.delete()
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
                emptyList()
            },
        ) {
            try {
                if (!outFile.exists() || outFile.length() == 0L || isSymlink(outFile)) {
                    return@suspendIo emptyList()
                }
                stagingDir.mkdirs()
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
                val displayName = "Capture_$stamp.jpg"
                val stagedFile = File(stagingDir, MediaMetadataHelper.opaqueStagingFileName(displayName))
                FileInputStream(outFile).use { input ->
                    FileOutputStream(stagedFile).use { output ->
                        val buffer = ByteArray(COPY_BUFFER_BYTES)
                        try {
                            while (true) {
                                val read = input.read(buffer)
                                if (read < 0) break
                                if (read > 0) output.write(buffer, 0, read)
                            }
                            output.flush()
                        } finally {
                            Arrays.fill(buffer, 0.toByte())
                        }
                    }
                }
                val meta = MediaMetadataHelper.extractPhotoMetadata(stagedFile)
                listOf(
                    HostStagedImportFile(
                        path = stagedFile.absolutePath,
                        name = displayName,
                        kind = "photo",
                        mimeType = "image/jpeg",
                        width = meta.width?.toLong(),
                        height = meta.height?.toLong(),
                        thumbnailBytes = meta.thumbnailBytes,
                        deleteAfterImport = true,
                    ),
                )
            } catch (_: Exception) {
                deleteRecursivelyNoFollow(stagingDir)
                emptyList()
            } finally {
                outFile.delete()
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            }
        }
    }

    private suspend fun stageUrisSuspend(
        uris: List<Uri>,
        includeAssetId: Boolean,
    ): List<HostStagedImportFile> {
        val appContext = activity.applicationContext
        val stagingDir = File(
            File(appContext.noBackupFilesDir, "import_staging"),
            UUID.randomUUID().toString(),
        )
        val stagingCanonical = try {
            stagingDir.canonicalPath
        } catch (_: Exception) {
            stagingDir.absolutePath
        }
        ShareReceiverActivity.activeStagingDirs.add(stagingCanonical)

        return suspendIo(
            onRejected = {
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
                emptyList()
            },
        ) {
            try {
                val staged = ArrayList<HostStagedImportFile>(uris.size)
                for (uri in uris) {
                    try {
                        MediaMetadataHelper.stageUri(
                            context = appContext,
                            uri = uri,
                            stagingDir = stagingDir,
                            assetId = if (includeAssetId) uri.toString() else null,
                        )?.let { map ->
                            mapToStagedImportFile(map)?.let { staged.add(it) }
                        }
                    } catch (_: Exception) {
                        // Skip broken/unreadable/rejected items cleanly.
                    }
                }
                if (staged.isEmpty()) {
                    deleteRecursivelyNoFollow(stagingDir)
                }
                staged
            } finally {
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            }
        }
    }

    private fun mapToStagedImportFile(map: Map<String, Any?>): HostStagedImportFile? {
        val path = map["path"] as? String ?: return null
        val name = map["name"] as? String ?: return null
        val kind = map["kind"] as? String ?: "file"
        val mimeType = map["mimeType"] as? String ?: "application/octet-stream"
        return HostStagedImportFile(
            path = path,
            name = name,
            kind = kind,
            mimeType = mimeType,
            assetId = map["assetId"] as? String,
            width = (map["width"] as? Number)?.toLong(),
            height = (map["height"] as? Number)?.toLong(),
            durationSeconds = (map["durationSeconds"] as? Number)?.toDouble(),
            thumbnailBytes = map["thumbnailBytes"] as? ByteArray,
            deleteAfterImport = (map["deleteAfterImport"] as? Boolean) ?: true,
        )
    }

    private fun executeIo(onRejected: (() -> Unit)? = null, block: () -> Unit) {
        try {
            ioExecutor.execute(block)
        } catch (_: RejectedExecutionException) {
            onRejected?.invoke()
        }
    }

    private fun extractUrisFromIntent(data: Intent): List<Uri> {
        val uris = ArrayList<Uri>()
        val clip = data.clipData
        if (clip != null && clip.itemCount > 0) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i).uri?.let { uris.add(it) }
            }
        } else {
            data.data?.let { uris.add(it) }
        }
        return uris
    }

    private fun resolvePrimaryTreePath(treeUri: Uri): String? {
        return try {
            if (treeUri.scheme != ContentResolver.SCHEME_CONTENT ||
                treeUri.authority != EXTERNAL_STORAGE_DOCUMENTS_AUTHORITY
            ) {
                return null
            }
            val docId = DocumentsContract.getTreeDocumentId(treeUri) ?: return null
            resolveValidatedPrimaryTreePath(
                scheme = treeUri.scheme,
                authority = treeUri.authority,
                treeDocumentId = docId,
                primaryRoot = Environment.getExternalStorageDirectory(),
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun copyBundleFromDocumentTree(srcTree: DocumentFile, dstDir: File) {
        val manifestDoc = srcTree.findFile("manifest.tml")
            ?: throw IllegalStateException("Selected folder is missing manifest.tml.")
        val reportedManifestLen = manifestDoc.length()
        if (reportedManifestLen > MAX_MANIFEST_BYTES) {
            throw IllegalStateException("manifest.tml exceeds 2 MiB size limit.")
        }
        dstDir.mkdirs()
        copyDocumentFileToLocal(manifestDoc, File(dstDir, "manifest.tml"), maxBytes = MAX_MANIFEST_BYTES)

        for (subName in ALLOWED_BUNDLE_SUBDIRS) {
            val subDoc = srcTree.findFile(subName) ?: continue
            if (!subDoc.isDirectory) continue
            val dstSub = File(dstDir, subName).apply { mkdirs() }
            for (child in subDoc.listFiles()) {
                if (!child.isFile) continue
                val safeName = MediaMetadataHelper.sanitizeFileName(child.name)
                copyDocumentFileToLocal(child, File(dstSub, safeName))
            }
        }
    }

    private fun copyDocumentFileToLocal(
        src: DocumentFile,
        dst: File,
        maxBytes: Long? = null,
    ) {
        var totalWritten = 0L
        try {
            activity.contentResolver.openInputStream(src.uri)?.use { input ->
                FileOutputStream(dst).use { output ->
                    val buf = ByteArray(COPY_BUFFER_BYTES)
                    while (true) {
                        val read = input.read(buf)
                        if (read < 0) break
                        if (read > 0) {
                            totalWritten += read
                            if (maxBytes != null && totalWritten > maxBytes) {
                                throw IllegalStateException("${src.name ?: "File"} exceeds maximum allowed size.")
                            }
                            output.write(buf, 0, read)
                        }
                    }
                    output.flush()
                }
            } ?: throw IllegalStateException("Failed to open stream for ${src.name}.")
        } catch (e: Exception) {
            try {
                if (dst.exists()) dst.delete()
            } catch (_: Exception) {
            }
            throw e
        }
    }

    private fun copyBundleToDocumentTree(srcDir: File, dstTree: DocumentFile) {
        if (isSymlink(srcDir)) throw SecurityException("Source bundle directory cannot be a symlink.")
        val manifestFile = File(srcDir, "manifest.tml")
        if (isSymlink(manifestFile) || !manifestFile.isFile) {
            throw IllegalStateException("Missing or invalid manifest.tml.")
        }
        copyLocalFileToDocumentTree(manifestFile, dstTree, "manifest.tml")

        for (subName in ALLOWED_BUNDLE_SUBDIRS) {
            val srcSub = File(srcDir, subName)
            if (isSymlink(srcSub)) throw SecurityException("Symlink rejected in bundle subdirectory: $subName")
            if (!srcSub.isDirectory) continue
            val dstSub = dstTree.findFile(subName) ?: dstTree.createDirectory(subName)
                ?: throw IllegalStateException("Failed to create $subName directory.")
            val children = srcSub.listFiles() ?: continue
            for (child in children) {
                if (isSymlink(child)) throw SecurityException("Symlink rejected inside $subName.")
                if (!child.isFile) continue
                copyLocalFileToDocumentTree(child, dstSub, child.name)
            }
        }
    }

    private fun copyLocalFileToDocumentTree(srcFile: File, dstParent: DocumentFile, name: String) {
        if (isSymlink(srcFile)) throw SecurityException("Symlink rejected during bundle export.")
        val resolver = activity.contentResolver
        val safParent = object : SafDirectory {
            override fun findFile(displayName: String): SafDocument? =
                dstParent.findFile(displayName)?.let { wrapSafDocument(it, resolver) }

            override fun createFile(mimeType: String, displayName: String): SafDocument? =
                dstParent.createFile(mimeType, displayName)?.let { wrapSafDocument(it, resolver) }
        }
        writeSafFileNonDestructively(safParent, name) { output ->
            FileInputStream(srcFile).use { input ->
                val buf = ByteArray(COPY_BUFFER_BYTES)
                try {
                    while (true) {
                        val read = input.read(buf)
                        if (read < 0) break
                        if (read > 0) output.write(buf, 0, read)
                    }
                } finally {
                    Arrays.fill(buf, 0.toByte())
                }
            }
        }
    }

    private fun wrapSafDocument(doc: DocumentFile, resolver: ContentResolver): SafDocument =
        object : SafDocument {
            override val isDirectory: Boolean get() = doc.isDirectory
            override fun openOutputStream(): OutputStream? = resolver.openOutputStream(doc.uri, "wt")
            override fun renameTo(displayName: String): Boolean = doc.renameTo(displayName)
            override fun delete(): Boolean = doc.delete()
        }

    private fun fileProviderUri(file: File, displayName: String? = null): Uri {
        val authority = "${activity.packageName}.fileprovider"
        return if (!displayName.isNullOrBlank()) {
            FileProvider.getUriForFile(activity, authority, file, displayName)
        } else {
            FileProvider.getUriForFile(activity, authority, file)
        }
    }
}
