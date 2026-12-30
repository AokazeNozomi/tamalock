package com.aokazenozomi.tamalock.transfer

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.fragment.app.FragmentActivity
import com.aokazenozomi.tamalock.AndroidPlatformBridge
import com.aokazenozomi.tamalock.HostDecryptedFile
import com.aokazenozomi.tamalock.HostStagedImportFile
import com.aokazenozomi.tamalock.ShareReceiverActivity
import com.aokazenozomi.tamalock.TamalockPigeonError
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
import java.io.File
import java.util.Arrays
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * Handles Android clipboard URI import, ephemeral share-sheet staging with
 * opaque filenames and in-place plaintext zeroization, and scoped cleanup of
 * leftover share/staging directories.
 */
internal class AndroidClipboardAndShareHelper(
    private val activity: FragmentActivity,
    private val launchers: AndroidPlatformBridge.ActivityLaunchers,
    private val mainHandler: Handler,
    private val executeIo: (onRejected: (() -> Unit)?, block: () -> Unit) -> Unit,
    private val fileTransferHelper: AndroidFileTransferHelper,
) {
    internal data class PreparedSharePayload<T>(
        val handles: ArrayList<T>,
        val mimeType: String,
        val cleanupDirs: List<File>,
    )

    private data class PreparedShare(
        val uris: ArrayList<Uri>,
        val mimeType: String,
        val cleanupDirs: List<File>,
    )

    companion object {
        private val shareCleanupExecutor: ScheduledExecutorService =
            Executors.newSingleThreadScheduledExecutor { r ->
                Thread(r, "tamalock-share-cleanup").apply { isDaemon = true }
            }

        /**
         * Verifies that [cleanupDirPath] resolves canonically to a non-symlink
         * directory strictly inside [cacheDir] whose top-level directory name
         * under [cacheDir] begins with `tamalock_share`.
         */
        internal fun validateShareCleanupDir(cacheDir: File, cleanupDirPath: String?): File? {
            if (cleanupDirPath.isNullOrBlank()) return null
            val candidate = File(cleanupDirPath)
            if (AndroidFileTransferHelper.isSymlink(candidate)) return null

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
                if (AndroidFileTransferHelper.isSymlink(cur)) return null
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
            if (AndroidFileTransferHelper.isSymlink(candidate) || !candidate.isFile) return null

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
                if (AndroidFileTransferHelper.isSymlink(cur)) return null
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
                } else if (!shareDir.isDirectory || AndroidFileTransferHelper.isSymlink(shareDir)) {
                    return null
                }
                for (entry in files) {
                    try {
                        val safeName = MediaMetadataHelper.sanitizeFileName(entry.name.ifBlank { "file.bin" })
                        val opaqueName = MediaMetadataHelper.opaqueStagingFileName(safeName)
                        val outFile = AndroidFileTransferHelper.uniqueFileInDir(shareDir, opaqueName)
                        outFile.writeBytes(entry.bytes)
                        handles.add(toHandle(outFile, safeName))
                        mimeTypes.add(MediaMetadataHelper.inferMimeType(safeName, null))
                    } finally {
                        Arrays.fill(entry.bytes, 0.toByte())
                    }
                }
                if (handles.isEmpty()) {
                    AndroidFileTransferHelper.deleteRecursivelyNoFollow(shareDir)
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
                    AndroidFileTransferHelper.deleteRecursivelyNoFollow(shareDir)
                }
                null
            } finally {
                zeroizeDecryptedFiles(files)
            }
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
                        AndroidFileTransferHelper.deleteRecursivelyNoFollow(child)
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
                        AndroidFileTransferHelper.deleteRecursivelyNoFollow(child)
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

    suspend fun readClipboardForImport(): List<HostStagedImportFile> {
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
        return fileTransferHelper.stageUrisSuspend(uris, includeAssetId = false)
    }

    suspend fun shareDecryptedFiles(files: List<HostDecryptedFile>): Boolean {
        if (files.isEmpty()) return false

        val cacheDir = activity.cacheDir
        val prepared = suspendOnIo<PreparedShare?>(
            executeIo = executeIo,
            onRejected = {
                zeroizeDecryptedFiles(files)
                null
            },
        ) {
            val shareDir = File(File(cacheDir, "tamalock_share"), UUID.randomUUID().toString())
            val staged = stageDecryptedShareFiles(shareDir, files) { outFile, displayName ->
                fileTransferHelper.fileProviderUri(outFile, displayName = displayName)
            } ?: return@suspendOnIo null
            PreparedShare(
                uris = staged.handles,
                mimeType = staged.mimeType,
                cleanupDirs = staged.cleanupDirs,
            )
        } ?: return false

        return launchShareIntentSuspend(prepared)
    }

    suspend fun shareStagedFiles(paths: List<String>, cleanupDirPath: String): Boolean {
        val prepared = suspendOnIo<PreparedShare?>(executeIo = executeIo, onRejected = { null }) {
            val cacheDir = activity.cacheDir
            val validatedCleanupDir = validateShareCleanupDir(cacheDir, cleanupDirPath)
                ?: throw TamalockPigeonError(
                    "invalid_argument",
                    "cleanupDirPath must be a non-symlink tamalock_share directory inside cacheDir.",
                    null,
                )

            if (paths.isEmpty()) {
                AndroidFileTransferHelper.deleteRecursivelyNoFollow(validatedCleanupDir)
                return@suspendOnIo null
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
                    uris.add(fileTransferHelper.fileProviderUri(validatedFile))
                    mimeTypes.add(MediaMetadataHelper.inferMimeType(validatedFile.name, null))
                }

                if (uris.isEmpty()) {
                    cleanupDirs.forEach { AndroidFileTransferHelper.deleteRecursivelyNoFollow(it) }
                    null
                } else {
                    PreparedShare(
                        uris = uris,
                        mimeType = if (mimeTypes.size == 1) mimeTypes.first() else "*/*",
                        cleanupDirs = cleanupDirs,
                    )
                }
            } catch (_: Exception) {
                cleanupDirs.forEach { AndroidFileTransferHelper.deleteRecursivelyNoFollow(it) }
                null
            }
        } ?: return false

        return launchShareIntentSuspend(prepared)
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
                                dirsToClean.forEach { dir ->
                                    AndroidFileTransferHelper.deleteRecursivelyNoFollow(dir)
                                }
                            },
                            60L,
                            TimeUnit.SECONDS,
                        )
                        if (completed.compareAndSet(false, true) && cont.isActive) {
                            cont.resume(true)
                        }
                    },
                    onLaunchError = { code, msg ->
                        executeIo(null) {
                            dirsToClean.forEach { dir ->
                                AndroidFileTransferHelper.deleteRecursivelyNoFollow(dir)
                            }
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
}
