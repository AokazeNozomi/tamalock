package com.aokazenozomi.tamalock

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.activity.result.ActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.fragment.app.FragmentActivity
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.crypto.BiometricKeyBridge
import com.aokazenozomi.tamalock.dragdrop.AndroidDragDropController
import com.aokazenozomi.tamalock.transfer.AndroidClipboardAndShareHelper
import com.aokazenozomi.tamalock.transfer.AndroidFileTransferHelper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Arrays
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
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
 *
 * File/bundle SAF transfers, clipboard/share staging, and drag-and-drop are
 * delegated to focused collaborators under `transfer/` and `dragdrop/`.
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

    companion object {
        const val SHARE_TARGET_CHANNEL = "com.aokazenozomi.tamalock/share_target"
        const val DESKTOP_DROP_CHANNEL = "com.aokazenozomi.tamalock/desktop_drop"

        const val PREFS_DEVICE = "tamalock_device"
        const val KEY_DEVICE_ID = "tamalock.device_id"
        const val PREFS_BOX_LABELS = "tamalock_box_labels"
        const val PREFS_APP = "tamalock_prefs"
        const val KEY_PREF_BLOCK_SCREEN_CAPTURE = "pref.blockScreenCapture"
        const val KEY_PREF_SYNCED_FOLDER_PATH = "pref.syncedFolderPath"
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

    private val fileTransferHelper = AndroidFileTransferHelper(
        activity = activity,
        launchers = launchers,
        executeIo = { onRejected, task -> executeIo(onRejected, task) },
    )
    private val clipboardAndShareHelper = AndroidClipboardAndShareHelper(
        activity = activity,
        launchers = launchers,
        mainHandler = mainHandler,
        executeIo = { onRejected, task -> executeIo(onRejected, task) },
        fileTransferHelper = fileTransferHelper,
    )
    private val dragDropController = AndroidDragDropController(
        activity = activity,
        mainHandler = mainHandler,
        executeIo = { onRejected, task -> executeIo(onRejected, task) },
        deleteRecursivelyNoFollow = { file -> AndroidFileTransferHelper.deleteRecursivelyNoFollow(file) },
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
        executeIo { AndroidClipboardAndShareHelper.cleanupStaleShareDirs(cacheDir, noBackupFilesDir) }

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
            executeIo {
                AndroidClipboardAndShareHelper.cleanupGlobalStagingIfAllLocked(
                    cacheDir,
                    noBackupFilesDir,
                )
            }
        }
    }

    override suspend fun syncSessionLockAll(boxes: List<HostBoxDomain>) {
        AndroidSessionKeyHolder.lockAll()
        dragDropController.revokeAll()
        TamalockDocumentsProvider.notifyRootsChanged(activity)
        val cacheDir = activity.cacheDir
        val noBackupFilesDir = activity.noBackupFilesDir
        executeIo {
            AndroidClipboardAndShareHelper.cleanupGlobalStagingIfAllLocked(
                cacheDir,
                noBackupFilesDir,
            )
        }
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
    // MediaImportApi (delegated to transfer collaborators)
    // -------------------------------------------------------------------------

    override suspend fun pickPhotos(deleteOriginals: Boolean): List<HostStagedImportFile> =
        fileTransferHelper.pickPhotos(deleteOriginals)

    override suspend fun captureFromCamera(): List<HostStagedImportFile> =
        fileTransferHelper.captureFromCamera()

    override suspend fun deletePhotoAssets(assetIds: List<String>): Boolean =
        fileTransferHelper.deletePhotoAssets(assetIds)

    override suspend fun pickFiles(allowMultiple: Boolean): List<HostStagedImportFile> =
        fileTransferHelper.pickFiles(allowMultiple)

    override suspend fun readClipboardForImport(): List<HostStagedImportFile> =
        clipboardAndShareHelper.readClipboardForImport()

    override suspend fun pickBundle(): String? =
        fileTransferHelper.pickBundle()

    override suspend fun pickSyncedFolder(): String? =
        fileTransferHelper.pickSyncedFolder()

    override suspend fun exportBundle(
        sourcePath: String,
        suggestedName: String,
        authorizedSyncedRoot: String?,
    ): Boolean = fileTransferHelper.exportBundle(sourcePath, suggestedName, authorizedSyncedRoot)

    override suspend fun shareDecryptedFiles(files: List<HostDecryptedFile>): Boolean =
        clipboardAndShareHelper.shareDecryptedFiles(files)

    override suspend fun shareStagedFiles(paths: List<String>, cleanupDirPath: String): Boolean =
        clipboardAndShareHelper.shareStagedFiles(paths, cleanupDirPath)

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

    private fun executeIo(onRejected: (() -> Unit)? = null, block: () -> Unit) {
        try {
            ioExecutor.execute(block)
        } catch (_: RejectedExecutionException) {
            onRejected?.invoke()
        }
    }
}
