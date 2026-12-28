package com.aokazenozomi.tamalock

import android.app.Activity
import android.content.ClipData
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Point
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.view.DragEvent
import android.view.View
import android.view.WindowManager
import androidx.activity.result.ActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import androidx.exifinterface.media.ExifInterface
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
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
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Unified Android MethodChannel handler implementing:
 * - `com.aokazenozomi.tamalock/platform`
 * - `com.aokazenozomi.tamalock/share_target`
 *
 * Matches the cross-platform contract in `lib/data/services/tamalock_platform_bridge.dart`
 * and `lib/data/services/share_target_service.dart`.
 */
class AndroidPlatformBridge(
    private val activity: FragmentActivity,
    private val launchers: ActivityLaunchers,
) : MethodChannel.MethodCallHandler {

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
     * all replies onto the Android main thread and can zeroize sensitive
     * [ByteArray] buffers immediately after Flutter serializes the reply.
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

        fun successAndZeroize(secret: ByteArray) {
            if (!replied.compareAndSet(false, true)) {
                Arrays.fill(secret, 0.toByte())
                return
            }
            val deliver = Runnable {
                try {
                    delegate.success(secret)
                } finally {
                    Arrays.fill(secret, 0.toByte())
                }
            }
            if (Looper.myLooper() == Looper.getMainLooper()) {
                deliver.run()
            } else {
                mainHandler.post(deliver)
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

    companion object {
        const val PLATFORM_CHANNEL = "com.aokazenozomi.tamalock/platform"
        const val SHARE_TARGET_CHANNEL = "com.aokazenozomi.tamalock/share_target"
        const val DESKTOP_DROP_CHANNEL = "com.aokazenozomi.tamalock/desktop_drop"
        private const val MAX_DROPPED_FILES = 512
        private const val OUTGOING_DRAG_GRACE_MS = 45_000L

        const val PREFS_DEVICE = "tamalock_device"
        const val KEY_DEVICE_ID = "tamalock.device_id"
        const val PREFS_BOX_LABELS = "tamalock_box_labels"
        const val PREFS_APP = "tamalock_prefs"
        const val KEY_PREF_BLOCK_SCREEN_CAPTURE = "pref.blockScreenCapture"
        const val KEY_PREF_SYNCED_FOLDER_PATH = "pref.syncedFolderPath"
        private const val DOUBLE_PREF_PREFIX = "__lb_double__:"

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
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor: ExecutorService = Executors.newFixedThreadPool(4) { r ->
        Thread(r, "tamalock-android-io").apply { isDaemon = true }
    }

    private var platformChannel: MethodChannel? = null
    private var shareTargetChannel: MethodChannel? = null
    private var desktopDropChannel: MethodChannel? = null
    private var dragHostView: View? = null

    private val dragLock = Any()
    private var activeOutgoingDragId: String? = null
    private var activeOutgoingDragShadow: Bitmap? = null
    private val dragBoxIdsByDragId = HashMap<String, String>()
    private val pendingDragRevokeRunnables = HashMap<String, Runnable>()
    private var incomingDragActive = false
    private var lastDragX = -1000.0
    private var lastDragY = -1000.0

    fun attach(messenger: BinaryMessenger) {
        platformChannel = MethodChannel(messenger, PLATFORM_CHANNEL).apply {
            setMethodCallHandler(this@AndroidPlatformBridge)
        }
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
        desktopDropChannel = MethodChannel(messenger, DESKTOP_DROP_CHANNEL).apply {
            setMethodCallHandler { call, result ->
                val safe = SafeResult(result, mainHandler)
                when (call.method) {
                    "startExternalDrag" -> handleStartExternalDrag(call, safe)
                    else -> safe.notImplemented()
                }
            }
        }
        attachDragListener()

        // Sweep any leftover ephemeral share/bundle/import staging folders from prior crashes.
        // Pending cold-start shares remain in ShareReceiverActivity.pendingSharedFiles until Dart
        // calls takePendingSharedFiles, so protectedStagingDirPaths() preserves them here.
        executeIo { cleanupStaleShareDirs() }

        // Forward media remote commands to Dart on main thread.
        MediaPlaybackService.remoteCommandListener = { _, payload ->
            mainHandler.post {
                platformChannel?.invokeMethod("remoteCommand", payload)
            }
        }
    }

    fun detach() {
        MediaPlaybackService.remoteCommandListener = null
        ShareReceiverActivity.registerLiveDelivery(null)
        revokeAllExternalDrags()
        mainHandler.removeCallbacksAndMessages(null)
        dragHostView?.setOnDragListener(null)
        dragHostView = null
        platformChannel?.setMethodCallHandler(null)
        shareTargetChannel?.setMethodCallHandler(null)
        desktopDropChannel?.setMethodCallHandler(null)
        platformChannel = null
        shareTargetChannel = null
        desktopDropChannel = null
        ioExecutor.shutdown()
    }

    fun emitHingeFolded() {
        mainHandler.post {
            platformChannel?.invokeMethod("hingeFolded", null)
        }
    }

    fun emitUnlockBoxRequested(boxId: String) {
        mainHandler.post {
            platformChannel?.invokeMethod("unlockBoxRequested", mapOf("boxId" to boxId))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val safeResult = SafeResult(result, mainHandler)
        when (call.method) {
            "getEnvironment" -> handleGetEnvironment(safeResult)
            "biometricSeedCreate" -> handleBiometricSeedCreate(call, safeResult)
            "biometricSeedFetch" -> handleBiometricSeedFetch(call, safeResult)
            "biometricSeedDelete" -> handleBiometricSeedDelete(call, safeResult)
            "syncDomains" -> handleSyncDomains(call, safeResult)
            "syncSessionUnlock" -> handleSyncSessionUnlock(call, safeResult)
            "listUnlockedSessionBoxIds" -> safeResult.success(AndroidSessionKeyHolder.listUnlockedBoxIds())
            "syncSessionLock" -> handleSyncSessionLock(call, safeResult)
            "syncSessionLockAll" -> handleSyncSessionLockAll(safeResult)
            "getBoxLabels" -> handleGetBoxLabels(safeResult)
            "setBoxLabel" -> handleSetBoxLabel(call, safeResult)
            "deleteBoxLabel" -> handleDeleteBoxLabel(call, safeResult)
            "getPrefs" -> handleGetPrefs(safeResult)
            "setPref" -> handleSetPref(call, safeResult)
            "setBlockScreenCapture" -> handleSetBlockScreenCapture(call, safeResult)
            "pickSyncedFolder" -> handlePickSyncedFolder(safeResult)
            "pickPhotos" -> handlePickPhotos(safeResult)
            "captureFromCamera" -> handleCaptureFromCamera(safeResult)
            "deletePhotoAssets" -> handleDeletePhotoAssets(call, safeResult)
            "pickFiles" -> handlePickFiles(call, safeResult)
            "pickBundle" -> handlePickBundle(safeResult)
            "exportBundle" -> handleExportBundle(call, safeResult)
            "shareDecryptedFiles" -> handleShareDecryptedFiles(call, safeResult)
            "shareStagedFiles" -> handleShareStagedFiles(call, safeResult)
            "updateNowPlaying" -> handleUpdateNowPlaying(call, safeResult)
            "clearNowPlaying" -> {
                MediaPlaybackService.clearNowPlaying(activity.applicationContext)
                safeResult.success(null)
            }
            "visionIsSupported" -> safeResult.success(false)
            "visionDetectCapabilities" -> safeResult.success(mapOf("hasSubject" to false, "hasText" to false))
            "visionPresentOverlay" -> safeResult.success("unsupported")
            "visionDismissOverlay" -> safeResult.success(null)
            "showDictionaryLookup" -> safeResult.success(false)
            "setPageContextMenus" -> safeResult.success(null)
            else -> safeResult.notImplemented()
        }
    }

    // -------------------------------------------------------------------------
    // Environment & Preferences
    // -------------------------------------------------------------------------

    private fun handleGetEnvironment(result: SafeResult) {
        val localBoxesDir = File(activity.noBackupFilesDir, "boxes").apply { mkdirs() }
        val devicePrefs = activity.getSharedPreferences(PREFS_DEVICE, Activity.MODE_PRIVATE)
        val deviceId = devicePrefs.getString(KEY_DEVICE_ID, null)
            ?.takeIf { it.isNotBlank() }
            ?: UUID.randomUUID().toString().lowercase().also { generated ->
                devicePrefs.edit().putString(KEY_DEVICE_ID, generated).apply()
            }

        val env = linkedMapOf<String, Any>(
            "biometryKind" to BiometricKeyBridge.detectBiometryKind(activity),
            "isICloudAvailable" to false,
            "cloudSyncKind" to "none",
            "localBoxesPath" to localBoxesDir.absolutePath,
            "deviceId" to deviceId,
            "supportsSyncedFolderConfig" to true,
            "supportsPhotoLibrary" to true,
            "supportsCamera" to activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY),
            "supportsDeletePhotoOriginals" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R),
            "supportsFoldPostures" to true,
            "supportsScreenCaptureBlock" to true,
            "supportsVisionOverlay" to false,
            "supportsNativePageLift" to false,
        )
        result.success(env)
    }

    private fun handleGetBoxLabels(result: SafeResult) {
        val prefs = activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
        val out = LinkedHashMap<String, String>()
        for ((k, v) in prefs.all) {
            if (v is String && v.isNotEmpty()) {
                out[k.lowercase()] = v
            }
        }
        result.success(out)
    }

    private fun handleSetBoxLabel(call: MethodCall, result: SafeResult) {
        val boxId = call.argument<String>("boxId")?.trim()?.lowercase()
        val name = call.argument<String>("name")
        if (boxId.isNullOrEmpty() || name == null) {
            result.error("invalid_argument", "boxId and name are required.", null)
            return
        }
        activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
            .edit()
            .putString(boxId, name)
            .apply()
        result.success(null)
    }

    private fun handleDeleteBoxLabel(call: MethodCall, result: SafeResult) {
        val boxId = call.argument<String>("boxId")?.trim()?.lowercase()
        if (!boxId.isNullOrEmpty()) {
            activity.getSharedPreferences(PREFS_BOX_LABELS, Activity.MODE_PRIVATE)
                .edit()
                .remove(boxId)
                .apply()
        }
        result.success(null)
    }

    private fun handleGetPrefs(result: SafeResult) {
        val prefs = activity.getSharedPreferences(PREFS_APP, Activity.MODE_PRIVATE)
        val out = LinkedHashMap<String, Any?>()
        for ((k, v) in prefs.all) {
            out[k] = when {
                v is String && v.startsWith(DOUBLE_PREF_PREFIX) ->
                    v.removePrefix(DOUBLE_PREF_PREFIX).toDoubleOrNull() ?: v
                else -> v
            }
        }
        (out[KEY_PREF_SYNCED_FOLDER_PATH] as? String)?.let {
            AndroidSessionKeyHolder.syncedFolderRootPath = it
        }
        result.success(out)
    }

    private fun handleSetPref(call: MethodCall, result: SafeResult) {
        val key = call.argument<String>("key")
        if (key.isNullOrEmpty()) {
            result.error("invalid_argument", "Preference key is required.", null)
            return
        }
        val value = call.argument<Any>("value")
        val editor = activity.getSharedPreferences(PREFS_APP, Activity.MODE_PRIVATE).edit()
        when (value) {
            null -> editor.remove(key)
            is Boolean -> editor.putBoolean(key, value)
            is Int -> editor.putInt(key, value)
            is Long -> editor.putLong(key, value)
            is Double -> editor.putString(key, "$DOUBLE_PREF_PREFIX$value")
            is Float -> editor.putFloat(key, value)
            is String -> editor.putString(key, value)
            else -> editor.putString(key, value.toString())
        }
        editor.apply()

        if (key == KEY_PREF_SYNCED_FOLDER_PATH) {
            AndroidSessionKeyHolder.syncedFolderRootPath = value as? String
            TamalockDocumentsProvider.notifyRootsChanged(activity)
        }
        result.success(null)
    }

    private fun handleSetBlockScreenCapture(call: MethodCall, result: SafeResult) {
        val enabled = call.argument<Boolean>("enabled") ?: true
        activity.runOnUiThread {
            if (enabled) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            result.success(null)
        }
    }

    // -------------------------------------------------------------------------
    // Biometric PQ Seed Keystore
    // -------------------------------------------------------------------------

    private fun handleBiometricSeedCreate(call: MethodCall, result: SafeResult) {
        val account = call.argument<String>("account")
        if (account.isNullOrBlank()) {
            result.error("invalid_argument", "account is required.", null)
            return
        }
        BiometricKeyBridge.createSeed96(
            activity = activity,
            account = account,
            onSuccess = { seed -> result.successAndZeroize(seed) },
            onError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handleBiometricSeedFetch(call: MethodCall, result: SafeResult) {
        val account = call.argument<String>("account")
        val reason = call.argument<String>("reason") ?: "Authenticate to unlock your box."
        if (account.isNullOrBlank()) {
            result.error("biometric_key_missing", "account is required.", null)
            return
        }
        BiometricKeyBridge.fetchSeed96(
            activity = activity,
            account = account,
            reason = reason,
            onSuccess = { seed -> result.successAndZeroize(seed) },
            onError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handleBiometricSeedDelete(call: MethodCall, result: SafeResult) {
        val account = call.argument<String>("account")
        if (account.isNullOrBlank()) {
            result.success(null)
            return
        }
        BiometricKeyBridge.deleteSeed96Async(activity, account) {
            result.success(null)
        }
    }

    // -------------------------------------------------------------------------
    // Session Key & SAF Domain Synchronization
    // -------------------------------------------------------------------------

    private fun handleSyncDomains(call: MethodCall, result: SafeResult) {
        val rawBoxes = call.argument<List<Map<String, Any?>>>("boxes").orEmpty()
        val parsed = rawBoxes.mapNotNull { map ->
            val id = map["id"] as? String ?: return@mapNotNull null
            val name = map["name"] as? String ?: "Box"
            AndroidSessionKeyHolder.BoxMetadata(id = id, name = name)
        }
        AndroidSessionKeyHolder.syncDomains(parsed)
        TamalockDocumentsProvider.notifyRootsChanged(activity)
        result.success(null)
    }

    private fun handleSyncSessionUnlock(call: MethodCall, result: SafeResult) {
        val boxId = call.argument<String>("boxId")
        val boxName = call.argument<String>("boxName") ?: "Box"
        val masterKeyBytes = call.argument<ByteArray>("masterKeyBytes")
        try {
            if (boxId.isNullOrBlank() || masterKeyBytes == null || masterKeyBytes.size != 32) {
                result.error("invalid_argument", "Valid boxId and 32-byte masterKeyBytes required.", null)
                return
            }
            AndroidSessionKeyHolder.unlock(boxId, boxName, masterKeyBytes)
            TamalockDocumentsProvider.notifyRootsChanged(activity)
            result.success(null)
        } finally {
            masterKeyBytes?.let { Arrays.fill(it, 0.toByte()) }
        }
    }

    private fun handleSyncSessionLock(call: MethodCall, result: SafeResult) {
        val boxId = call.argument<String>("boxId")
        if (!boxId.isNullOrBlank()) {
            AndroidSessionKeyHolder.lock(boxId)
            revokeExternalDragsForBox(boxId)
            TamalockDocumentsProvider.notifyRootsChanged(activity)
        }
        executeIo { cleanupStaleShareDirs() }
        result.success(null)
    }

    private fun handleSyncSessionLockAll(result: SafeResult) {
        AndroidSessionKeyHolder.lockAll()
        revokeAllExternalDrags()
        TamalockDocumentsProvider.notifyRootsChanged(activity)
        executeIo { cleanupStaleShareDirs() }
        result.success(null)
    }

    // -------------------------------------------------------------------------
    // Bidirectional Drag-and-Drop (Zero-Disk-Plaintext Outgoing Streams)
    // -------------------------------------------------------------------------

    private fun attachDragListener() {
        val host = activity.findViewById<View>(android.R.id.content) ?: activity.window?.decorView
        dragHostView = host
        host?.setOnDragListener { _, event -> handleDragEvent(event) }
    }

    private fun logicalPoint(event: DragEvent): Pair<Double, Double> {
        val density = activity.resources.displayMetrics.density.coerceAtLeast(1f).toDouble()
        return (event.x.toDouble() / density) to (event.y.toDouble() / density)
    }

    private fun handleDragEvent(event: DragEvent): Boolean {
        val localDragId = event.localState as? String
        when (event.action) {
            DragEvent.ACTION_DRAG_STARTED -> {
                if (localDragId != null) {
                    return synchronized(dragLock) {
                        activeOutgoingDragId == localDragId ||
                            dragBoxIdsByDragId.containsKey(localDragId)
                    }
                }
                if (event.clipDescription == null) return false
                synchronized(dragLock) {
                    incomingDragActive = false
                    lastDragX = -1000.0
                    lastDragY = -1000.0
                }
                return true
            }
            DragEvent.ACTION_DRAG_ENTERED -> {
                if (localDragId != null) return true
                val (dx, dy) = logicalPoint(event)
                synchronized(dragLock) {
                    incomingDragActive = true
                    lastDragX = dx
                    lastDragY = dy
                }
                mainHandler.post {
                    desktopDropChannel?.invokeMethod("dragEntered", mapOf("x" to dx, "y" to dy))
                }
                return true
            }
            DragEvent.ACTION_DRAG_LOCATION -> {
                if (localDragId != null) return true
                val (dx, dy) = logicalPoint(event)
                val emit = synchronized(dragLock) {
                    if (abs(dx - lastDragX) >= 1.0 || abs(dy - lastDragY) >= 1.0) {
                        incomingDragActive = true
                        lastDragX = dx
                        lastDragY = dy
                        true
                    } else {
                        false
                    }
                }
                if (emit) {
                    mainHandler.post {
                        desktopDropChannel?.invokeMethod("dragUpdated", mapOf("x" to dx, "y" to dy))
                    }
                }
                return true
            }
            DragEvent.ACTION_DRAG_EXITED -> {
                if (localDragId != null) return true
                synchronized(dragLock) {
                    incomingDragActive = false
                }
                mainHandler.post {
                    desktopDropChannel?.invokeMethod("dragExited", null)
                }
                return true
            }
            DragEvent.ACTION_DROP -> {
                if (localDragId != null) return false
                val (dx, dy) = logicalPoint(event)
                synchronized(dragLock) {
                    incomingDragActive = false
                }
                val clip = event.clipData
                if (clip == null || clip.itemCount == 0) {
                    mainHandler.post { desktopDropChannel?.invokeMethod("dragExited", null) }
                    return false
                }
                val uris = ArrayList<Uri>(clip.itemCount.coerceAtMost(MAX_DROPPED_FILES))
                for (i in 0 until clip.itemCount) {
                    if (uris.size >= MAX_DROPPED_FILES) break
                    clip.getItemAt(i).uri?.let { uris.add(it) }
                }
                if (uris.isEmpty()) {
                    mainHandler.post { desktopDropChannel?.invokeMethod("dragExited", null) }
                    return false
                }
                val dropPerms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    try {
                        activity.requestDragAndDropPermissions(event)
                    } catch (_: Exception) {
                        null
                    }
                } else {
                    null
                }
                stageDroppedUrisAsync(uris, dx, dy, dropPerms)
                return true
            }
            DragEvent.ACTION_DRAG_ENDED -> {
                if (localDragId != null) {
                    handleOutgoingDragEnded(localDragId, event.result)
                    return true
                }
                val wasIncoming = synchronized(dragLock) {
                    val active = incomingDragActive
                    incomingDragActive = false
                    active
                }
                if (wasIncoming) {
                    mainHandler.post { desktopDropChannel?.invokeMethod("dragExited", null) }
                }
                return true
            }
            else -> return false
        }
    }

    private fun stageDroppedUrisAsync(
        uris: List<Uri>,
        dropX: Double,
        dropY: Double,
        dropPerms: android.view.DragAndDropPermissions?,
    ) {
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

        executeIo(onRejected = {
            try {
                dropPerms?.release()
            } catch (_: Exception) {
            }
            ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            mainHandler.post { desktopDropChannel?.invokeMethod("dragExited", null) }
        }) {
            try {
                val staged = ArrayList<Map<String, Any?>>(uris.size)
                for (uri in uris) {
                    try {
                        MediaMetadataHelper.stageUri(
                            context = appContext,
                            uri = uri,
                            stagingDir = stagingDir,
                            assetId = null,
                        )?.let { staged.add(it) }
                    } catch (_: Exception) {
                        // Skip unsafe/rejected/unreadable URIs cleanly.
                    }
                }
                if (staged.isEmpty()) {
                    deleteRecursivelyNoFollow(stagingDir)
                    mainHandler.post { desktopDropChannel?.invokeMethod("dragExited", null) }
                } else {
                    mainHandler.post {
                        desktopDropChannel?.invokeMethod(
                            "filesDropped",
                            mapOf("files" to staged, "x" to dropX, "y" to dropY),
                        )
                    }
                }
            } finally {
                try {
                    dropPerms?.release()
                } catch (_: Exception) {
                }
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            }
        }
    }

    private fun handleStartExternalDrag(call: MethodCall, result: SafeResult) {
        val previewPng = call.argument<ByteArray>("previewPng")
        try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) {
                result.success(false)
                return
            }
            val dragId = call.argument<String>("dragId")?.trim().orEmpty()
            val boxId = call.argument<String>("boxId")?.trim()?.lowercase().orEmpty()
            val rawItems = call.argument<List<Map<String, Any?>>>("items").orEmpty()
            val hostView = dragHostView
            if (dragId.isEmpty() ||
                boxId.isEmpty() ||
                rawItems.isEmpty() ||
                hostView == null ||
                !AndroidSessionKeyHolder.isUnlocked(boxId)
            ) {
                result.success(false)
                return
            }

            synchronized(dragLock) {
                if (activeOutgoingDragId != null) {
                    result.success(false)
                    return
                }
            }

            val specs = ArrayList<TamalockDragTokenRegistry.DragItemSpec>()
            for (raw in rawItems) {
                val kind = (raw["kind"] as? String)?.lowercase() ?: "file"
                if (kind == "folder") continue
                val itemId = raw["id"] as? String ?: continue
                val name = raw["name"] as? String ?: "item"
                val mime = raw["mimeType"] as? String ?: "application/octet-stream"
                val size = (raw["sizeBytes"] as? Number)?.toLong() ?: 0L
                specs.add(
                    TamalockDragTokenRegistry.DragItemSpec(
                        itemId = itemId,
                        displayName = name,
                        mimeType = mime,
                        sizeBytes = size,
                    ),
                )
            }
            if (specs.isEmpty()) {
                result.success(false)
                return
            }

            val entries = TamalockDragTokenRegistry.registerSession(
                dragId = dragId,
                boxId = boxId,
                items = specs,
            )
            if (entries.isEmpty()) {
                result.success(false)
                return
            }

            val authority = "${activity.packageName}.dragprovider"
            val mimeTypes = entries.map { it.mimeType }.distinct().toTypedArray()
            val firstUri = Uri.parse("content://$authority/item/${entries.first().token}")
            val clipData = ClipData("Tamalock", mimeTypes, ClipData.Item(firstUri))
            for (idx in 1 until entries.size) {
                val itemUri = Uri.parse("content://$authority/item/${entries[idx].token}")
                clipData.addItem(ClipData.Item(itemUri))
            }

            val shadowBitmap = decodeBoundedDragShadowBitmap(previewPng)
            val shadowBuilder = buildDragShadowBuilder(shadowBitmap, entries.size)
            // Populate outgoing drag state before startDragAndDrop because Android
            // dispatches ACTION_DRAG_STARTED synchronously on the host view.
            val reserved = synchronized(dragLock) {
                if (activeOutgoingDragId != null) {
                    false
                } else {
                    activeOutgoingDragId = dragId
                    activeOutgoingDragShadow = shadowBitmap
                    dragBoxIdsByDragId[dragId] = boxId
                    true
                }
            }
            if (!reserved) {
                shadowBitmap?.recycle()
                TamalockDragTokenRegistry.revokeSession(dragId)
                result.success(false)
                return
            }
            val started = try {
                hostView.startDragAndDrop(
                    clipData,
                    shadowBuilder,
                    dragId,
                    View.DRAG_FLAG_GLOBAL or View.DRAG_FLAG_GLOBAL_URI_READ,
                )
            } catch (_: Exception) {
                false
            }

            if (started) {
                result.success(true)
            } else {
                val shadowToRecycle = synchronized(dragLock) {
                    dragBoxIdsByDragId.remove(dragId)
                    pendingDragRevokeRunnables.remove(dragId)?.let { mainHandler.removeCallbacks(it) }
                    if (activeOutgoingDragId == dragId) {
                        activeOutgoingDragId = null
                        activeOutgoingDragShadow.also { activeOutgoingDragShadow = null }
                    } else {
                        null
                    }
                }
                shadowToRecycle?.recycle()
                TamalockDragTokenRegistry.revokeSession(dragId)
                result.success(false)
            }
        } finally {
            previewPng?.let { Arrays.fill(it, 0.toByte()) }
        }
    }

    private fun handleOutgoingDragEnded(dragId: String, accepted: Boolean) {
        val shadowToRecycle: Bitmap?
        synchronized(dragLock) {
            shadowToRecycle = if (activeOutgoingDragId == dragId) {
                activeOutgoingDragId = null
                activeOutgoingDragShadow.also { activeOutgoingDragShadow = null }
            } else {
                null
            }
            if (!accepted) {
                pendingDragRevokeRunnables.remove(dragId)?.let { mainHandler.removeCallbacks(it) }
                dragBoxIdsByDragId.remove(dragId)
            }
        }
        shadowToRecycle?.recycle()

        if (!accepted) {
            TamalockDragTokenRegistry.revokeSession(dragId)
            mainHandler.post {
                desktopDropChannel?.invokeMethod(
                    "cancelExternalDragSession",
                    mapOf("dragId" to dragId),
                )
            }
            return
        }

        // Keep read-only tokens briefly alive while the receiving app streams
        // the reliable pipe, then revoke deterministically.
        val revokeTask = Runnable {
            synchronized(dragLock) {
                pendingDragRevokeRunnables.remove(dragId)
                dragBoxIdsByDragId.remove(dragId)
            }
            TamalockDragTokenRegistry.revokeSession(dragId)
            desktopDropChannel?.invokeMethod(
                "cancelExternalDragSession",
                mapOf("dragId" to dragId),
            )
        }
        synchronized(dragLock) {
            pendingDragRevokeRunnables.remove(dragId)?.let { mainHandler.removeCallbacks(it) }
            pendingDragRevokeRunnables[dragId] = revokeTask
        }
        mainHandler.postDelayed(revokeTask, OUTGOING_DRAG_GRACE_MS)
    }

    private fun revokeExternalDragsForBox(boxId: String) {
        val canonical = AndroidSessionKeyHolder.normalizeBoxId(boxId)
        val revokedIds = LinkedHashSet<String>()
        revokedIds.addAll(TamalockDragTokenRegistry.revokeForBox(canonical))
        val host = dragHostView
        var cancelSystemDrag = false
        var shadowToRecycle: Bitmap? = null
        synchronized(dragLock) {
            val matching = dragBoxIdsByDragId.entries
                .filter { it.value == canonical }
                .map { it.key }
            for (dragId in matching) {
                revokedIds.add(dragId)
                dragBoxIdsByDragId.remove(dragId)
                pendingDragRevokeRunnables.remove(dragId)?.let { mainHandler.removeCallbacks(it) }
                if (activeOutgoingDragId == dragId) {
                    activeOutgoingDragId = null
                    shadowToRecycle = activeOutgoingDragShadow
                    activeOutgoingDragShadow = null
                    cancelSystemDrag = true
                }
            }
        }
        val cleanupAction = Runnable {
            try {
                if (cancelSystemDrag && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    host?.cancelDragAndDrop()
                }
            } catch (_: Exception) {
            } finally {
                shadowToRecycle?.recycle()
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            cleanupAction.run()
        } else {
            mainHandler.post(cleanupAction)
        }
        for (dragId in revokedIds) {
            mainHandler.post {
                desktopDropChannel?.invokeMethod(
                    "cancelExternalDragSession",
                    mapOf("dragId" to dragId),
                )
            }
        }
    }

    private fun revokeAllExternalDrags() {
        val revokedIds = LinkedHashSet<String>()
        revokedIds.addAll(TamalockDragTokenRegistry.revokeAll())
        val host = dragHostView
        val cancelSystemDrag: Boolean
        val shadowToRecycle: Bitmap?
        synchronized(dragLock) {
            revokedIds.addAll(dragBoxIdsByDragId.keys)
            dragBoxIdsByDragId.clear()
            for (r in pendingDragRevokeRunnables.values) {
                mainHandler.removeCallbacks(r)
            }
            pendingDragRevokeRunnables.clear()
            cancelSystemDrag = activeOutgoingDragId != null
            activeOutgoingDragId = null
            shadowToRecycle = activeOutgoingDragShadow
            activeOutgoingDragShadow = null
        }
        val cleanupAction = Runnable {
            try {
                if (cancelSystemDrag && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    host?.cancelDragAndDrop()
                }
            } catch (_: Exception) {
            } finally {
                shadowToRecycle?.recycle()
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            cleanupAction.run()
        } else {
            mainHandler.post(cleanupAction)
        }
        for (dragId in revokedIds) {
            mainHandler.post {
                desktopDropChannel?.invokeMethod(
                    "cancelExternalDragSession",
                    mapOf("dragId" to dragId),
                )
            }
        }
    }

    private fun decodeBoundedDragShadowBitmap(previewPng: ByteArray?): Bitmap? {
        if (previewPng == null || previewPng.isEmpty()) return null
        return try {
            val maxPx = (96f * activity.resources.displayMetrics.density.coerceAtLeast(1f))
                .roundToInt()
                .coerceIn(64, 384)
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(previewPng, 0, previewPng.size, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            var sample = 1
            val longest = max(bounds.outWidth, bounds.outHeight)
            while ((longest / (sample * 2)) >= maxPx) sample *= 2
            val decoded = BitmapFactory.decodeByteArray(
                previewPng,
                0,
                previewPng.size,
                BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                },
            ) ?: return null
            val (tw, th) = MediaMetadataHelper.computeBoundedThumbnailSize(
                decoded.width,
                decoded.height,
                maxDim = maxPx,
            )
            if (tw > 0 && th > 0 && (tw != decoded.width || th != decoded.height)) {
                val scaled = Bitmap.createScaledBitmap(decoded, tw, th, true)
                if (scaled !== decoded) decoded.recycle()
                scaled
            } else {
                decoded
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun buildDragShadowBuilder(shadowBitmap: Bitmap?, itemCount: Int): View.DragShadowBuilder {
        val density = activity.resources.displayMetrics.density.coerceAtLeast(1f)
        val sizePx = (72f * density).roundToInt()
        val width = shadowBitmap?.width ?: sizePx
        val height = shadowBitmap?.height ?: sizePx
        return object : View.DragShadowBuilder() {
            override fun onProvideShadowMetrics(outShadowSize: Point, outShadowTouchPoint: Point) {
                outShadowSize.set(width, height)
                outShadowTouchPoint.set(width / 2, height / 2)
            }

            override fun onDrawShadow(canvas: Canvas) {
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                if (shadowBitmap != null && !shadowBitmap.isRecycled) {
                    canvas.drawBitmap(shadowBitmap, 0f, 0f, paint)
                } else {
                    paint.color = Color.argb(220, 40, 44, 52)
                    val radius = 14f * density
                    canvas.drawRoundRect(
                        RectF(0f, 0f, width.toFloat(), height.toFloat()),
                        radius,
                        radius,
                        paint,
                    )
                }
                if (itemCount > 1) {
                    val badgeRadius = 12f * density
                    val cx = width - badgeRadius
                    val cy = badgeRadius
                    paint.color = Color.rgb(10, 132, 255)
                    canvas.drawCircle(cx, cy, badgeRadius, paint)
                    paint.color = Color.WHITE
                    paint.textAlign = Paint.Align.CENTER
                    paint.textSize = 11f * density
                    val baseline = cy - (paint.descent() + paint.ascent()) / 2f
                    canvas.drawText(itemCount.toString(), cx, baseline, paint)
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // Native Pickers, Synced Folder, Bundle Import/Export & Media Trash
    // -------------------------------------------------------------------------

    private fun handlePickSyncedFolder(result: SafeResult) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
            )
        }
        launchers.launchOpenDocumentTree(
            intent = intent,
            callback = { activityResult ->
                val treeUri = activityResult.data?.data
                if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
                    result.success(null)
                    return@launchOpenDocumentTree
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

                executeIo(onRejected = {
                    result.error("io_unavailable", "Platform bridge detached.", null)
                }) {
                    val primaryPath = resolvePrimaryTreePath(treeUri)
                    val candidateDir = primaryPath?.let { File(it) }
                    if (candidateDir != null && verifyWritableDirectory(candidateDir)) {
                        AndroidSessionKeyHolder.syncedFolderRootPath = candidateDir.absolutePath
                        TamalockDocumentsProvider.notifyRootsChanged(activity)
                        result.success(candidateDir.absolutePath)
                    } else {
                        result.error(
                            "synced_folder_permission",
                            "Android Scoped Storage denied direct access to this folder. Choose an app-accessible synced folder or grant storage access.",
                            null,
                        )
                    }
                }
            },
            onLaunchError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handlePickPhotos(result: SafeResult) {
        val request = PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)
        launchers.launchPickVisualMedia(
            request = request,
            callback = { uris ->
                if (uris.isEmpty()) {
                    result.success(emptyList<Map<String, Any?>>())
                    return@launchPickVisualMedia
                }
                stageUrisAsync(uris, includeAssetId = true, result = result)
            },
            onLaunchError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handleCaptureFromCamera(result: SafeResult) {
        if (!activity.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)) {
            result.success(emptyList<Map<String, Any?>>())
            return
        }
        val cameraDir = File(activity.cacheDir, "tamalock_camera").apply { mkdirs() }
        val outFile = File(cameraDir, "Capture_${UUID.randomUUID()}.jpg")
        val contentUri = try {
            fileProviderUri(outFile)
        } catch (e: Exception) {
            outFile.delete()
            result.error("camera_unavailable", e.message ?: "Unable to prepare camera output.", null)
            return
        }

        launchers.launchTakePicture(
            outputUri = contentUri,
            callback = { success ->
                if (!success) {
                    executeIo { outFile.delete() }
                    result.success(emptyList<Map<String, Any?>>())
                    return@launchTakePicture
                }
                stageCapturedPhotoAsync(outFile, result)
            },
            onLaunchError = { code, msg ->
                executeIo { outFile.delete() }
                result.error(code, msg, null)
            },
        )
    }

    private fun stageCapturedPhotoAsync(outFile: File, result: SafeResult) {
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

        executeIo(onRejected = {
            outFile.delete()
            ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            result.success(emptyList<Map<String, Any?>>())
        }) {
            try {
                if (!outFile.exists() || outFile.length() == 0L || isSymlink(outFile)) {
                    result.success(emptyList<Map<String, Any?>>())
                    return@executeIo
                }
                stagingDir.mkdirs()
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
                val displayName = "Capture_$stamp.jpg"
                val stagedFile = File(stagingDir, "${UUID.randomUUID().toString().take(8)}_$displayName")
                FileInputStream(outFile).use { input ->
                    FileOutputStream(stagedFile).use { output ->
                        val buffer = ByteArray(COPY_BUFFER_BYTES)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            if (read > 0) output.write(buffer, 0, read)
                        }
                        output.flush()
                    }
                }
                val entry = LinkedHashMap<String, Any?>()
                entry["path"] = stagedFile.absolutePath
                entry["name"] = displayName
                entry["kind"] = "photo"
                entry["mimeType"] = "image/jpeg"
                entry["deleteAfterImport"] = true
                extractCapturedPhotoMeta(stagedFile)?.let { (w, h, thumb) ->
                    if (w != null) entry["width"] = w
                    if (h != null) entry["height"] = h
                    if (thumb != null) entry["thumbnailBytes"] = thumb
                }
                result.success(listOf(entry))
            } catch (_: Exception) {
                deleteRecursivelyNoFollow(stagingDir)
                result.success(emptyList<Map<String, Any?>>())
            } finally {
                outFile.delete()
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            }
        }
    }

    private fun extractCapturedPhotoMeta(file: File): Triple<Int?, Int?, ByteArray?>? {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            val rawW = bounds.outWidth
            val rawH = bounds.outHeight
            if (rawW <= 0 || rawH <= 0) return null

            val orientation = try {
                ExifInterface(file.absolutePath).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }
            val rotated90 = orientation == ExifInterface.ORIENTATION_ROTATE_90 ||
                orientation == ExifInterface.ORIENTATION_ROTATE_270 ||
                orientation == ExifInterface.ORIENTATION_TRANSPOSE ||
                orientation == ExifInterface.ORIENTATION_TRANSVERSE
            val finalW = if (rotated90) rawH else rawW
            val finalH = if (rotated90) rawW else rawH

            var sample = 1
            val longest = max(rawW, rawH)
            while ((longest / (sample * 2)) >= MediaMetadataHelper.MAX_THUMBNAIL_DIMENSION) {
                sample *= 2
            }
            val decoded = BitmapFactory.decodeFile(
                file.absolutePath,
                BitmapFactory.Options().apply {
                    inSampleSize = sample
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                },
            )
            val thumbBytes = decoded?.let { bmp ->
                try {
                    val matrix = Matrix()
                    val oriented = when (orientation) {
                        ExifInterface.ORIENTATION_ROTATE_90 -> { matrix.postRotate(90f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_ROTATE_180 -> { matrix.postRotate(180f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_ROTATE_270 -> { matrix.postRotate(270f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> { matrix.postScale(-1f, 1f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_FLIP_VERTICAL -> { matrix.postScale(1f, -1f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_TRANSPOSE -> { matrix.postRotate(90f); matrix.postScale(-1f, 1f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        ExifInterface.ORIENTATION_TRANSVERSE -> { matrix.postRotate(270f); matrix.postScale(-1f, 1f); Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true) }
                        else -> bmp
                    }
                    try {
                        val (targetW, targetH) = MediaMetadataHelper.computeBoundedThumbnailSize(oriented.width, oriented.height)
                        val scaled = if (targetW > 0 && targetH > 0 && (targetW != oriented.width || targetH != oriented.height)) {
                            Bitmap.createScaledBitmap(oriented, targetW, targetH, true)
                        } else {
                            oriented
                        }
                        try {
                            ByteArrayOutputStream().use { out ->
                                scaled.compress(Bitmap.CompressFormat.JPEG, 82, out)
                                out.toByteArray()
                            }
                        } finally {
                            if (scaled !== oriented) scaled.recycle()
                        }
                    } finally {
                        if (oriented !== bmp) oriented.recycle()
                    }
                } finally {
                    bmp.recycle()
                }
            }
            Triple(finalW, finalH, thumbBytes)
        } catch (_: Exception) {
            null
        }
    }

    private fun handleDeletePhotoAssets(call: MethodCall, result: SafeResult) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success(false)
            return
        }
        val assetIds = call.argument<List<String>>("assetIds").orEmpty()
        if (assetIds.isEmpty()) {
            result.success(false)
            return
        }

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

        if (mediaUris.isEmpty()) {
            result.success(false)
            return
        }

        try {
            val pendingIntent = MediaStore.createTrashRequest(activity.contentResolver, mediaUris, true)
            val request = IntentSenderRequest.Builder(pendingIntent.intentSender).build()
            launchers.launchIntentSender(
                request = request,
                callback = { activityResult ->
                    result.success(activityResult.resultCode == Activity.RESULT_OK)
                },
                onLaunchError = { _, _ -> result.success(false) },
            )
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handlePickFiles(call: MethodCall, result: SafeResult) {
        val allowMultiple = call.argument<Boolean>("allowMultiple") ?: true
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        launchers.launchOpenDocument(
            intent = intent,
            callback = { activityResult ->
                if (activityResult.resultCode != Activity.RESULT_OK || activityResult.data == null) {
                    result.success(emptyList<Map<String, Any?>>())
                    return@launchOpenDocument
                }
                val uris = extractUrisFromIntent(activityResult.data!!)
                if (uris.isEmpty()) {
                    result.success(emptyList<Map<String, Any?>>())
                    return@launchOpenDocument
                }
                stageUrisAsync(uris, includeAssetId = false, result = result)
            },
            onLaunchError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handlePickBundle(result: SafeResult) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        launchers.launchOpenDocumentTree(
            intent = intent,
            callback = { activityResult ->
                val treeUri = activityResult.data?.data
                if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
                    result.success(null)
                    return@launchOpenDocumentTree
                }
                executeIo(onRejected = {
                    result.error("bundle_import_failed", "Platform bridge detached.", null)
                }) {
                    val parentDir = File(activity.cacheDir, "tamalock_bundle_${UUID.randomUUID()}")
                    try {
                        val treeDoc = DocumentFile.fromTreeUri(activity, treeUri)
                            ?: throw IllegalStateException("Unable to read selected folder.")
                        val rawName = treeDoc.name?.removeSuffix(".tamalock")?.takeIf { it.isNotBlank() } ?: "import"
                        val safeBase = MediaMetadataHelper.sanitizeFileName(rawName, "import")
                        val safeName = if (safeBase.lowercase(Locale.US).endsWith(".tamalock")) {
                            safeBase
                        } else {
                            "$safeBase.tamalock"
                        }
                        val destDir = File(parentDir, safeName)
                        copyBundleFromDocumentTree(treeDoc, destDir)
                        result.success(destDir.absolutePath)
                    } catch (e: Exception) {
                        deleteRecursivelyNoFollow(parentDir)
                        result.error("bundle_import_failed", e.message ?: "Invalid .tamalock bundle.", null)
                    }
                }
            },
            onLaunchError = { code, msg -> result.error(code, msg, null) },
        )
    }

    private fun handleExportBundle(call: MethodCall, result: SafeResult) {
        val sourcePath = call.argument<String>("sourcePath")
        val suggestedName = call.argument<String>("suggestedName") ?: "box.tamalock"
        if (sourcePath.isNullOrBlank()) {
            result.error("invalid_argument", "sourcePath is required.", null)
            return
        }
        val sourceDir = validateAuthorizedBundleSource(
            TamalockDocumentsProvider.searchRoots(activity),
            sourcePath,
        )
        if (sourceDir == null) {
            result.error("invalid_argument", "sourcePath is not an authorized .tamalock bundle.", null)
            return
        }

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        launchers.launchOpenDocumentTree(
            intent = intent,
            callback = { activityResult ->
                val treeUri = activityResult.data?.data
                if (activityResult.resultCode != Activity.RESULT_OK || treeUri == null) {
                    result.success(false)
                    return@launchOpenDocumentTree
                }
                executeIo(onRejected = { result.success(false) }) {
                    try {
                        val parentDoc = DocumentFile.fromTreeUri(activity, treeUri)
                            ?: throw IllegalStateException("Selected destination is not writable.")
                        val safeDirName = MediaMetadataHelper.sanitizeFileName(suggestedName, "box")
                            .let { if (it.endsWith(".tamalock")) it else "$it.tamalock" }
                        val targetDir = parentDoc.findFile(safeDirName)
                            ?: parentDoc.createDirectory(safeDirName)
                            ?: throw IllegalStateException("Failed to create destination folder.")

                        copyBundleToDocumentTree(sourceDir, targetDir)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
            },
            onLaunchError = { code, msg -> result.error(code, msg, null) },
        )
    }

    // -------------------------------------------------------------------------
    // Ephemeral Share Export via FileProvider
    // -------------------------------------------------------------------------

    private fun handleShareDecryptedFiles(call: MethodCall, result: SafeResult) {
        val rawFiles = call.argument<List<Map<String, Any?>>>("files").orEmpty()
        if (rawFiles.isEmpty()) {
            result.success(false)
            return
        }

        executeIo(onRejected = { result.success(false) }) {
            val shareDir = File(File(activity.cacheDir, "tamalock_share"), UUID.randomUUID().toString())
            shareDir.mkdirs()
            val uris = ArrayList<Uri>()
            val mimeTypes = HashSet<String>()
            try {
                for (entry in rawFiles) {
                    val rawName = entry["name"] as? String ?: "file.bin"
                    val bytes = entry["bytes"] as? ByteArray ?: continue
                    val safeName = MediaMetadataHelper.sanitizeFileName(rawName)
                    val outFile = uniqueFileInDir(shareDir, safeName)
                    outFile.writeBytes(bytes)
                    uris.add(fileProviderUri(outFile))
                    mimeTypes.add(MediaMetadataHelper.inferMimeType(safeName, null))
                }
                if (uris.isEmpty()) {
                    deleteRecursivelyNoFollow(shareDir)
                    result.success(false)
                    return@executeIo
                }
                launchShareIntent(
                    uris = uris,
                    mimeType = if (mimeTypes.size == 1) mimeTypes.first() else "*/*",
                    cleanupDirs = listOf(shareDir),
                    result = result,
                )
            } catch (_: Exception) {
                deleteRecursivelyNoFollow(shareDir)
                result.success(false)
            }
        }
    }

    private fun handleShareStagedFiles(call: MethodCall, result: SafeResult) {
        val paths = call.argument<List<String>>("paths").orEmpty()
        val cleanupDirPath = call.argument<String>("cleanupDirPath")

        executeIo(onRejected = { result.success(false) }) {
            val cacheDir = activity.cacheDir
            val validatedCleanupDir = validateShareCleanupDir(cacheDir, cleanupDirPath)
            if (validatedCleanupDir == null) {
                result.error(
                    "invalid_argument",
                    "cleanupDirPath must be a non-symlink tamalock_share directory inside cacheDir.",
                    null,
                )
                return@executeIo
            }

            if (paths.isEmpty()) {
                deleteRecursivelyNoFollow(validatedCleanupDir)
                result.success(false)
                return@executeIo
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
                    result.success(false)
                    return@executeIo
                }

                launchShareIntent(
                    uris = uris,
                    mimeType = if (mimeTypes.size == 1) mimeTypes.first() else "*/*",
                    cleanupDirs = cleanupDirs,
                    result = result,
                )
            } catch (_: Exception) {
                cleanupDirs.forEach { deleteRecursivelyNoFollow(it) }
                result.success(false)
            }
        }
    }

    private fun launchShareIntent(
        uris: ArrayList<Uri>,
        mimeType: String,
        cleanupDirs: List<File>,
        result: SafeResult,
    ) {
        val sendIntent = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).apply {
                type = mimeType
                putExtra(Intent.EXTRA_STREAM, uris.first())
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                type = mimeType
                putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        val chooser = Intent.createChooser(sendIntent, "Share")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)

        val dirsToClean = cleanupDirs.toList()
        mainHandler.post {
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
                    result.success(true)
                },
                onLaunchError = { code, msg ->
                    executeIo {
                        dirsToClean.forEach { dir -> deleteRecursivelyNoFollow(dir) }
                    }
                    result.error(code, msg, null)
                },
            )
        }
    }

    // -------------------------------------------------------------------------
    // Now Playing / MediaSession
    // -------------------------------------------------------------------------

    private fun handleUpdateNowPlaying(call: MethodCall, result: SafeResult) {
        val title = call.argument<String>("title") ?: "Tamalock Audio"
        val artist = call.argument<String>("artist")
        val durationSeconds = (call.argument<Number>("durationSeconds"))?.toDouble() ?: 0.0
        val positionSeconds = (call.argument<Number>("positionSeconds"))?.toDouble() ?: 0.0
        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
        val playbackRate = (call.argument<Number>("playbackRate"))?.toDouble() ?: 1.0
        val artworkBytes = call.argument<ByteArray>("artworkBytes")

        MediaPlaybackService.updateNowPlaying(
            context = activity.applicationContext,
            title = title,
            artist = artist,
            durationSeconds = durationSeconds,
            positionSeconds = positionSeconds,
            isPlaying = isPlaying,
            playbackRate = playbackRate,
            artworkBytes = artworkBytes,
        )
        result.success(null)
    }

    // -------------------------------------------------------------------------
    // Internal Helpers
    // -------------------------------------------------------------------------

    private fun executeIo(onRejected: (() -> Unit)? = null, block: () -> Unit) {
        try {
            ioExecutor.execute(block)
        } catch (_: RejectedExecutionException) {
            onRejected?.invoke()
        }
    }

    private fun stageUrisAsync(
        uris: List<Uri>,
        includeAssetId: Boolean,
        result: SafeResult,
    ) {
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

        executeIo(onRejected = {
            ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            result.success(emptyList<Map<String, Any?>>())
        }) {
            try {
                val staged = ArrayList<Map<String, Any?>>(uris.size)
                for (uri in uris) {
                    try {
                        MediaMetadataHelper.stageUri(
                            context = appContext,
                            uri = uri,
                            stagingDir = stagingDir,
                            assetId = if (includeAssetId) uri.toString() else null,
                        )?.let { staged.add(it) }
                    } catch (_: Exception) {
                        // Skip broken/unreadable/rejected items cleanly.
                    }
                }
                if (staged.isEmpty()) {
                    deleteRecursivelyNoFollow(stagingDir)
                }
                result.success(staged)
            } finally {
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
            }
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
        dstParent.findFile(name)?.delete()
        val dstDoc = dstParent.createFile("application/octet-stream", name)
            ?: throw IllegalStateException("Failed to create exported file $name.")
        FileInputStream(srcFile).use { input ->
            activity.contentResolver.openOutputStream(dstDoc.uri, "wt")?.use { output ->
                val buf = ByteArray(COPY_BUFFER_BYTES)
                while (true) {
                    val read = input.read(buf)
                    if (read < 0) break
                    if (read > 0) output.write(buf, 0, read)
                }
                output.flush()
            } ?: throw IllegalStateException("Failed to open output stream for $name.")
        }
    }

    private fun fileProviderUri(file: File): Uri =
        FileProvider.getUriForFile(activity, "${activity.packageName}.fileprovider", file)

    private fun uniqueFileInDir(dir: File, fileName: String): File {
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

    private fun cleanupStaleShareDirs() {
        val cacheChildren = activity.cacheDir.listFiles()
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
        val importStagingRoot = File(activity.noBackupFilesDir, "import_staging")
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
}
