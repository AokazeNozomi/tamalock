package com.aokazenozomi.tamalock

import android.app.AuthenticationRequiredException
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.res.AssetFileDescriptor
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.Point
import android.os.CancellationSignal
import android.os.OperationCanceledException
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.crypto.TamalockVaultCrypto
import java.io.File
import java.io.FileNotFoundException
import java.util.Arrays
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ExecutorService
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/**
 * Android Storage Access Framework (SAF) [DocumentsProvider] exposing Tamalock
 * vaults in the system Files app with **zero plaintext files on disk** and
 * **zero leaked filenames when locked**.
 *
 * - Locked boxes throw [AuthenticationRequiredException] with a [PendingIntent]
 *   launching [MainActivity] so Android's Files UI offers a real unlock flow.
 * - Unlocked boxes decrypt `.tmm` CRDT metadata logs strictly in RAM and stream
 *   `.tmi` chunked `TML2` blobs directly through
 *   [ParcelFileDescriptor.createReliablePipe] in O(1) ~64 KiB memory, calling
 *   [ParcelFileDescriptor.closeWithError] on any GCM failure, truncation, or
 *   cancellation.
 */
class TamalockDocumentsProvider : DocumentsProvider() {

    companion object {
        const val EXTRA_UNLOCK_BOX_ID = "com.aokazenozomi.tamalock.EXTRA_UNLOCK_BOX_ID"

        private const val PREFIX_BOX = "box:"
        private const val PREFIX_FOLDER = "folder:"
        private const val PREFIX_ITEM = "item:"

        private val DEFAULT_ROOT_PROJECTION = arrayOf(
            Root.COLUMN_ROOT_ID,
            Root.COLUMN_MIME_TYPES,
            Root.COLUMN_FLAGS,
            Root.COLUMN_ICON,
            Root.COLUMN_TITLE,
            Root.COLUMN_SUMMARY,
            Root.COLUMN_DOCUMENT_ID,
        )

        private val DEFAULT_DOCUMENT_PROJECTION = arrayOf(
            Document.COLUMN_DOCUMENT_ID,
            Document.COLUMN_MIME_TYPE,
            Document.COLUMN_DISPLAY_NAME,
            Document.COLUMN_LAST_MODIFIED,
            Document.COLUMN_FLAGS,
            Document.COLUMN_SIZE,
        )

        private val streamExecutor: ExecutorService = ThreadPoolExecutor(
            4,
            4,
            30L,
            TimeUnit.SECONDS,
            ArrayBlockingQueue(32),
            { r ->
                Thread(r, "tamalock-saf-stream").apply { isDaemon = true }
            },
            ThreadPoolExecutor.AbortPolicy(),
        ).apply {
            allowCoreThreadTimeOut(true)
        }

        fun notifyRootsChanged(context: Context) {
            try {
                val authority = "${context.packageName}.documents"
                context.contentResolver.notifyChange(
                    DocumentsContract.buildRootsUri(authority),
                    null,
                )
            } catch (_: Exception) {
            }
        }

        internal fun searchRoots(ctx: Context): List<File> {
            val roots = ArrayList<File>(2)
            roots.add(File(ctx.noBackupFilesDir, "boxes"))
            val synced = AndroidSessionKeyHolder.syncedFolderRootPath
                ?: ctx.getSharedPreferences(AndroidPlatformBridge.PREFS_APP, Context.MODE_PRIVATE)
                    .getString(AndroidPlatformBridge.KEY_PREF_SYNCED_FOLDER_PATH, null)
            if (!synced.isNullOrBlank() && !synced.startsWith("content://")) {
                val dir = File(synced)
                if (!TamalockVaultCrypto.isSymlink(dir) && dir.isDirectory) roots.add(dir)
            }
            return roots
        }

        internal fun isChildDocumentForIndex(
            parentDocumentId: String?,
            documentId: String?,
            loadIndexIfUnlocked: (String) -> TamalockVaultCrypto.DecryptedBoxIndex?,
        ): Boolean {
            if (parentDocumentId.isNullOrBlank() || documentId.isNullOrBlank()) return false
            if (parentDocumentId == documentId) {
                return when {
                    documentId.startsWith(PREFIX_BOX) ->
                        TamalockVaultCrypto.parseSafeId(documentId.removePrefix(PREFIX_BOX)) != null
                    documentId.startsWith(PREFIX_FOLDER) ->
                        TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_FOLDER)) != null
                    documentId.startsWith(PREFIX_ITEM) ->
                        TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_ITEM)) != null
                    else -> false
                }
            }

            val childIsFolder = documentId.startsWith(PREFIX_FOLDER)
            val childIsItem = documentId.startsWith(PREFIX_ITEM)
            if (!childIsFolder && !childIsItem) return false
            val (childBoxId, childId) = if (childIsFolder) {
                TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_FOLDER))
            } else {
                TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_ITEM))
            } ?: return false

            return when {
                parentDocumentId.startsWith(PREFIX_BOX) -> {
                    val parentBoxId = TamalockVaultCrypto.parseSafeId(parentDocumentId.removePrefix(PREFIX_BOX))
                        ?: return false
                    childBoxId.equals(parentBoxId, ignoreCase = true)
                }
                parentDocumentId.startsWith(PREFIX_FOLDER) -> {
                    val (parentBoxId, parentFolderId) =
                        TamalockVaultCrypto.parsePairId(parentDocumentId.removePrefix(PREFIX_FOLDER))
                            ?: return false
                    if (!childBoxId.equals(parentBoxId, ignoreCase = true)) return false
                    val index = loadIndexIfUnlocked(parentBoxId) ?: return false
                    var currentParentId = if (childIsFolder) {
                        index.folders[childId]?.parentFolderId
                    } else {
                        index.items[childId]?.parentFolderId
                    }
                    val visited = HashSet<String>()
                    while (currentParentId != null) {
                        if (currentParentId == parentFolderId) return true
                        if (!visited.add(currentParentId)) return false
                        currentParentId = index.folders[currentParentId]?.parentFolderId
                    }
                    false
                }
                else -> false
            }
        }

        internal fun locateBundleDir(ctx: Context, boxId: String): File? {
            for (root in searchRoots(ctx)) {
                val candidate = File(root, "$boxId.tamalock")
                val manifest = File(candidate, "manifest.tml")
                if (!TamalockVaultCrypto.isSymlink(candidate) &&
                    candidate.isDirectory &&
                    !TamalockVaultCrypto.isSymlink(manifest) &&
                    manifest.isFile
                ) {
                    return candidate
                }
            }
            return null
        }
    }

    override fun onCreate(): Boolean = true

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val cols = projection ?: DEFAULT_ROOT_PROJECTION
        val cursor = MatrixCursor(cols)
        val ctx = context ?: return cursor

        val boxes = discoverBoxes(ctx)
        for (box in boxes) {
            val unlocked = AndroidSessionKeyHolder.isUnlocked(box.id)
            cursor.newRow().apply {
                add(Root.COLUMN_ROOT_ID, box.id)
                add(Root.COLUMN_DOCUMENT_ID, "$PREFIX_BOX${box.id}")
                add(Root.COLUMN_TITLE, box.name)
                add(Root.COLUMN_SUMMARY, if (unlocked) "Unlocked" else "Locked")
                add(Root.COLUMN_FLAGS, Root.FLAG_LOCAL_ONLY or Root.FLAG_SUPPORTS_IS_CHILD)
                add(Root.COLUMN_MIME_TYPES, "*/*")
                add(Root.COLUMN_ICON, R.mipmap.ic_launcher)
            }
        }
        return cursor
    }

    override fun isChildDocument(parentDocumentId: String?, documentId: String?): Boolean =
        isChildDocumentForIndex(parentDocumentId, documentId) { boxId ->
            context?.let { loadBoxIndexIfUnlocked(it, boxId) }
        }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val cols = projection ?: DEFAULT_DOCUMENT_PROJECTION
        val cursor = MatrixCursor(cols)
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable.")

        when {
            documentId.startsWith(PREFIX_BOX) -> {
                val boxId = TamalockVaultCrypto.parseSafeId(documentId.removePrefix(PREFIX_BOX))
                    ?: throw FileNotFoundException("Invalid box document ID.")
                val boxName = resolveBoxDisplayName(ctx, boxId)
                addDirectoryRow(cursor, documentId, boxName, 0L)
            }
            documentId.startsWith(PREFIX_FOLDER) -> {
                val (boxId, folderId) = TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_FOLDER))
                    ?: throw FileNotFoundException("Invalid folder document ID.")
                val index = loadBoxIndexIfUnlocked(ctx, boxId)
                    ?: throw AuthenticationRequiredException(
                        SecurityException("Box is locked"),
                        buildUnlockPendingIntent(ctx, boxId),
                    )
                val folder = index.folders[folderId]
                    ?: throw FileNotFoundException("Folder not found.")
                addDirectoryRow(cursor, documentId, folder.name, folder.updatedAtMs)
            }
            documentId.startsWith(PREFIX_ITEM) -> {
                val (boxId, itemId) = TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_ITEM))
                    ?: throw FileNotFoundException("Invalid item document ID.")
                val index = loadBoxIndexIfUnlocked(ctx, boxId)
                    ?: throw AuthenticationRequiredException(
                        SecurityException("Box is locked"),
                        buildUnlockPendingIntent(ctx, boxId),
                    )
                val item = index.items[itemId]
                    ?: throw FileNotFoundException("Item not found.")
                addItemRow(cursor, boxId, item)
            }
            else -> throw FileNotFoundException("Unknown documentId: $documentId")
        }
        return cursor
    }

    override fun queryChildDocuments(
        parentDocumentId: String,
        projection: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val cols = projection ?: DEFAULT_DOCUMENT_PROJECTION
        val cursor = MatrixCursor(cols)
        val ctx = context ?: return cursor

        val boxId: String
        val parentFolderId: String?

        when {
            parentDocumentId.startsWith(PREFIX_BOX) -> {
                boxId = TamalockVaultCrypto.parseSafeId(parentDocumentId.removePrefix(PREFIX_BOX)) ?: return cursor
                parentFolderId = null
            }
            parentDocumentId.startsWith(PREFIX_FOLDER) -> {
                val pair = TamalockVaultCrypto.parsePairId(parentDocumentId.removePrefix(PREFIX_FOLDER)) ?: return cursor
                boxId = pair.first
                parentFolderId = pair.second
            }
            else -> return cursor
        }

        // Strict zero-leakage when locked: throw standard SAF AuthenticationRequiredException.
        val index = loadBoxIndexIfUnlocked(ctx, boxId)
            ?: throw AuthenticationRequiredException(
                SecurityException("Box is locked"),
                buildUnlockPendingIntent(ctx, boxId),
            )

        val childFolders = index.folders.values
            .filter { it.parentFolderId == parentFolderId }
            .sortedBy { it.name.lowercase() }
        for (folder in childFolders) {
            addDirectoryRow(cursor, "$PREFIX_FOLDER$boxId:${folder.id}", folder.name, folder.updatedAtMs)
        }

        val childItems = index.items.values
            .filter { it.parentFolderId == parentFolderId && it.attachedToItemId == null }
            .sortedBy { it.name.lowercase() }
        for (item in childItems) {
            addItemRow(cursor, boxId, item)
        }

        return cursor
    }

    override fun openDocument(
        documentId: String,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        if (mode != "r") {
            throw UnsupportedOperationException("Tamalock SAF provider is read-only.")
        }
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable.")
        if (!documentId.startsWith(PREFIX_ITEM)) {
            throw FileNotFoundException("Only encrypted items can be opened.")
        }
        val (boxId, itemId) = TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_ITEM))
            ?: throw FileNotFoundException("Invalid item document ID.")

        val masterKey = AndroidSessionKeyHolder.copyMasterKey(boxId)
            ?: throw AuthenticationRequiredException(
                SecurityException("Box is locked"),
                buildUnlockPendingIntent(ctx, boxId),
            )

        val bundleDir = locateBundleDir(ctx, boxId)
        if (bundleDir == null) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted box bundle not found.")
        }
        val itemsDir = File(bundleDir, "items")
        val encryptedFile = File(itemsDir, "$itemId.tmi")
        if (TamalockVaultCrypto.isSymlink(itemsDir) ||
            TamalockVaultCrypto.isSymlink(encryptedFile) ||
            !encryptedFile.isFile
        ) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted item blob not found.")
        }

        val pipe = ParcelFileDescriptor.createReliablePipe()
        val readSide = pipe[0]
        val writeSide = pipe[1]

        try {
            streamExecutor.execute {
                TamalockVaultCrypto.streamDecryptTml2ToPipe(
                    boxId = boxId,
                    encryptedFile = encryptedFile,
                    expectedItemUuid = itemId,
                    masterKey = masterKey,
                    writeFd = writeSide,
                    signal = signal,
                )
            }
        } catch (_: RejectedExecutionException) {
            try {
                readSide.close()
            } catch (_: Exception) {
            }
            try {
                writeSide.close()
            } catch (_: Exception) {
            }
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Too many concurrent vault streams.")
        }

        return readSide
    }

    override fun openDocumentThumbnail(
        documentId: String,
        sizeHint: Point?,
        signal: CancellationSignal?,
    ): AssetFileDescriptor {
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable.")
        if (!documentId.startsWith(PREFIX_ITEM)) {
            throw FileNotFoundException("Thumbnails are only available for items.")
        }
        val (boxId, itemId) = TamalockVaultCrypto.parsePairId(documentId.removePrefix(PREFIX_ITEM))
            ?: throw FileNotFoundException("Invalid item document ID.")

        val masterKey = AndroidSessionKeyHolder.copyMasterKey(boxId)
            ?: throw SecurityException("Box is locked.")

        val bundleDir = locateBundleDir(ctx, boxId)
        if (bundleDir == null) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted box bundle not found.")
        }
        val thumbsDir = File(bundleDir, "thumbs")
        val thumbFile = File(thumbsDir, "$itemId.tmt")
        if (TamalockVaultCrypto.isSymlink(thumbsDir) ||
            TamalockVaultCrypto.isSymlink(thumbFile) ||
            !thumbFile.isFile ||
            thumbFile.length() > 8L * 1024L * 1024L + 64L
        ) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted thumbnail not found.")
        }

        val pipe = ParcelFileDescriptor.createReliablePipe()
        val readSide = pipe[0]
        val writeSide = pipe[1]

        try {
            streamExecutor.execute {
                var thumbKey: ByteArray? = null
                var plaintext: ByteArray? = null
                var closed = false
                try {
                    if (signal?.isCanceled == true) {
                        throw OperationCanceledException("Thumbnail request canceled.")
                    }
                    if (!AndroidSessionKeyHolder.isUnlocked(boxId)) {
                        throw OperationCanceledException("Box locked")
                    }
                    thumbKey = TamalockVaultCrypto.hkdfSha512(
                        ikm = masterKey,
                        info = "tamalock.v2.thumb:$itemId".toByteArray(Charsets.UTF_8),
                        outputLength = 32,
                    )
                    val sealed = thumbFile.readBytes()
                    plaintext = TamalockVaultCrypto.openSealedBlob(
                        sealed = sealed,
                        key = thumbKey,
                        aad = "tamalock.v2.thumb:$itemId".toByteArray(Charsets.UTF_8),
                    )
                    if (signal?.isCanceled == true) {
                        throw OperationCanceledException("Thumbnail request canceled.")
                    }
                    if (!AndroidSessionKeyHolder.isUnlocked(boxId)) {
                        throw OperationCanceledException("Box locked")
                    }
                    val out = TamalockVaultCrypto.PollablePipeOutputStream(
                        fd = writeSide.fileDescriptor,
                        isCanceled = {
                            signal?.isCanceled == true || !AndroidSessionKeyHolder.isUnlocked(boxId)
                        },
                    )
                    out.write(plaintext)
                    out.flush()
                    writeSide.close()
                    closed = true
                } catch (e: Exception) {
                    if (!closed) {
                        val errorMessage = if (!AndroidSessionKeyHolder.isUnlocked(boxId)) {
                            "Box locked"
                        } else {
                            e.message ?: "Failed to decrypt thumbnail."
                        }
                        try {
                            writeSide.closeWithError(errorMessage)
                            closed = true
                        } catch (_: Exception) {
                            try {
                                writeSide.close()
                            } catch (_: Exception) {
                            }
                            closed = true
                        }
                    }
                } finally {
                    if (!closed) {
                        try {
                            writeSide.closeWithError("Thumbnail decryption aborted.")
                        } catch (_: Exception) {
                            try {
                                writeSide.close()
                            } catch (_: Exception) {
                            }
                        }
                    }
                    Arrays.fill(masterKey, 0.toByte())
                    thumbKey?.let { Arrays.fill(it, 0.toByte()) }
                    plaintext?.let { Arrays.fill(it, 0.toByte()) }
                }
            }
        } catch (_: RejectedExecutionException) {
            try {
                readSide.close()
            } catch (_: Exception) {
            }
            try {
                writeSide.close()
            } catch (_: Exception) {
            }
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Too many concurrent vault streams.")
        }

        return AssetFileDescriptor(readSide, 0L, AssetFileDescriptor.UNKNOWN_LENGTH)
    }

    // -------------------------------------------------------------------------
    // Unlock PendingIntent & Cursor Row Helpers
    // -------------------------------------------------------------------------

    private fun buildUnlockPendingIntent(ctx: Context, boxId: String): PendingIntent {
        val unlockIntent = Intent(ctx, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_UNLOCK_BOX_ID, boxId)
        }
        return PendingIntent.getActivity(
            ctx,
            boxId.hashCode(),
            unlockIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun addDirectoryRow(
        cursor: MatrixCursor,
        documentId: String,
        displayName: String,
        lastModifiedMs: Long,
    ) {
        cursor.newRow().apply {
            add(Document.COLUMN_DOCUMENT_ID, documentId)
            add(Document.COLUMN_DISPLAY_NAME, displayName)
            add(Document.COLUMN_MIME_TYPE, Document.MIME_TYPE_DIR)
            add(Document.COLUMN_FLAGS, 0)
            add(Document.COLUMN_SIZE, null)
            add(Document.COLUMN_LAST_MODIFIED, lastModifiedMs.takeIf { it > 0L })
        }
    }

    private fun addItemRow(cursor: MatrixCursor, boxId: String, item: TamalockVaultCrypto.ItemEntry) {
        val flags = if (item.hasThumbnail) Document.FLAG_SUPPORTS_THUMBNAIL else 0
        cursor.newRow().apply {
            add(Document.COLUMN_DOCUMENT_ID, "$PREFIX_ITEM$boxId:${item.id}")
            add(Document.COLUMN_DISPLAY_NAME, item.name)
            add(Document.COLUMN_MIME_TYPE, item.mimeType)
            add(Document.COLUMN_FLAGS, flags)
            add(Document.COLUMN_SIZE, item.sizeBytes)
            add(Document.COLUMN_LAST_MODIFIED, item.updatedAtMs.takeIf { it > 0L })
        }
    }

    // -------------------------------------------------------------------------
    // Box Discovery & Encrypted Metadata Index Reconstruction (RAM-Only)
    // -------------------------------------------------------------------------

    private fun discoverBoxes(ctx: Context): List<AndroidSessionKeyHolder.BoxMetadata> {
        val known = AndroidSessionKeyHolder.listKnownBoxes()
        if (known.isNotEmpty()) return known

        val labelsPrefs = ctx.getSharedPreferences(
            AndroidPlatformBridge.PREFS_BOX_LABELS,
            Context.MODE_PRIVATE,
        )
        val discovered = LinkedHashMap<String, AndroidSessionKeyHolder.BoxMetadata>()
        for (root in searchRoots(ctx)) {
            val children = root.listFiles() ?: continue
            for (child in children) {
                if (TamalockVaultCrypto.isSymlink(child) || !child.isDirectory || !child.name.endsWith(".tamalock")) continue
                val manifest = File(child, "manifest.tml")
                if (TamalockVaultCrypto.isSymlink(manifest) || !manifest.isFile) continue
                val boxId = TamalockVaultCrypto.parseSafeId(child.name.removeSuffix(".tamalock")) ?: continue
                val label = labelsPrefs.getString(boxId, null)?.takeIf { it.isNotBlank() }
                    ?: "Encrypted Box"
                discovered[boxId] = AndroidSessionKeyHolder.BoxMetadata(id = boxId, name = label)
            }
        }
        return discovered.values.toList()
    }

    private fun resolveBoxDisplayName(ctx: Context, boxId: String): String {
        AndroidSessionKeyHolder.getBoxName(boxId)?.let { return it }
        val prefs = ctx.getSharedPreferences(
            AndroidPlatformBridge.PREFS_BOX_LABELS,
            Context.MODE_PRIVATE,
        )
        return prefs.getString(boxId, null)?.takeIf { it.isNotBlank() } ?: "Encrypted Box"
    }

    private fun loadBoxIndexIfUnlocked(ctx: Context, boxId: String): TamalockVaultCrypto.DecryptedBoxIndex? {
        val masterKey = AndroidSessionKeyHolder.copyMasterKey(boxId) ?: return null
        try {
            val bundleDir = locateBundleDir(ctx, boxId)
                ?: return TamalockVaultCrypto.DecryptedBoxIndex(emptyMap(), emptyMap())
            val metaDir = File(bundleDir, "meta")
            if (TamalockVaultCrypto.isSymlink(metaDir) || !metaDir.isDirectory) {
                return TamalockVaultCrypto.DecryptedBoxIndex(emptyMap(), emptyMap())
            }
            val files = metaDir.listFiles()?.toList()
                ?: return TamalockVaultCrypto.DecryptedBoxIndex(emptyMap(), emptyMap())
            return TamalockVaultCrypto.replayMetaLogFiles(boxId, masterKey, files)
        } finally {
            Arrays.fill(masterKey, 0.toByte())
        }
    }
}
