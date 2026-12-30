package com.aokazenozomi.tamalock.transfer

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import androidx.activity.result.ActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import androidx.documentfile.provider.DocumentFile
import androidx.fragment.app.FragmentActivity
import com.aokazenozomi.tamalock.AndroidPlatformBridge
import com.aokazenozomi.tamalock.HostStagedImportFile
import com.aokazenozomi.tamalock.ShareReceiverActivity
import com.aokazenozomi.tamalock.TamalockDocumentsProvider
import com.aokazenozomi.tamalock.TamalockPigeonError
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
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
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

internal suspend fun <T> suspendOnIo(
    executeIo: (onRejected: (() -> Unit)?, block: () -> Unit) -> Unit,
    onRejected: () -> T,
    block: () -> T,
): T = suspendCancellableCoroutine { cont ->
    val completed = AtomicBoolean(false)
    cont.invokeOnCancellation { completed.set(true) }
    executeIo({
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

/**
 * Handles Android photo/camera/file pickers, SAF synced-folder validation,
 * `.tamalock` bundle import/export with non-destructive temp+backup SAF swaps,
 * and private staging into `noBackupFilesDir/import_staging/`.
 */
internal class AndroidFileTransferHelper(
    private val activity: FragmentActivity,
    private val launchers: AndroidPlatformBridge.ActivityLaunchers,
    private val executeIo: (onRejected: (() -> Unit)?, block: () -> Unit) -> Unit,
) {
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

    companion object {
        private val ALLOWED_BUNDLE_SUBDIRS = setOf("items", "thumbs", "subs", "meta")
        private const val COPY_BUFFER_BYTES = 64 * 1024
        internal const val MAX_MANIFEST_BYTES = 2L * 1024L * 1024L // 2 MiB
        internal const val EXTERNAL_STORAGE_DOCUMENTS_AUTHORITY =
            "com.android.externalstorage.documents"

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
    }

    suspend fun pickPhotos(deleteOriginals: Boolean): List<HostStagedImportFile> {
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

    suspend fun captureFromCamera(): List<HostStagedImportFile> {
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
            executeIo(null) { outFile.delete() }
            throw e
        }

        if (!success) {
            executeIo(null) { outFile.delete() }
            return emptyList()
        }
        return stageCapturedPhotoSuspend(outFile)
    }

    suspend fun deletePhotoAssets(assetIds: List<String>): Boolean {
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

    suspend fun pickFiles(allowMultiple: Boolean): List<HostStagedImportFile> {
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

    suspend fun pickBundle(): String? {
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

        return suspendOnIo(
            executeIo = executeIo,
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

    suspend fun pickSyncedFolder(): String? {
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

        return suspendOnIo(
            executeIo = executeIo,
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

    suspend fun exportBundle(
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

        return suspendOnIo(executeIo = executeIo, onRejected = { false }) {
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

    suspend fun stageUrisSuspend(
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

        return suspendOnIo(
            executeIo = executeIo,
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
                        )?.let { record ->
                            staged.add(record.toHostStagedImportFile())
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

    fun fileProviderUri(file: File, displayName: String? = null): Uri {
        val authority = "${activity.packageName}.fileprovider"
        return if (!displayName.isNullOrBlank()) {
            FileProvider.getUriForFile(activity, authority, file, displayName)
        } else {
            FileProvider.getUriForFile(activity, authority, file)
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

        return suspendOnIo(
            executeIo = executeIo,
            onRejected = {
                outFile.delete()
                ShareReceiverActivity.activeStagingDirs.remove(stagingCanonical)
                emptyList()
            },
        ) {
            try {
                if (!outFile.exists() || outFile.length() == 0L || isSymlink(outFile)) {
                    return@suspendOnIo emptyList()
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
                    StagedFileRecord(
                        path = stagedFile.absolutePath,
                        name = displayName,
                        kind = "photo",
                        mimeType = "image/jpeg",
                        width = meta.width,
                        height = meta.height,
                        thumbnailBytes = meta.thumbnailBytes,
                        deleteAfterImport = true,
                    ).toHostStagedImportFile(),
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
                    try {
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
                    } finally {
                        Arrays.fill(buf, 0.toByte())
                    }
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
}
