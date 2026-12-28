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
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructPollfd
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.FileDescriptor
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException
import java.io.OutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.file.Files
import java.util.Arrays
import java.util.UUID
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ExecutorService
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import kotlin.math.min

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

        private const val TML2_HEADER_SIZE = 48
        private const val GCM_NONCE_SIZE = 12
        private const val GCM_TAG_SIZE = 16
        private const val MAX_PLAINTEXT_SIZE = 1L shl 40 // 1 TiB
        private const val MAX_META_LOG_BYTES = 16 * 1024 * 1024L
        private const val MAX_META_LOG_FILES = 64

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

        // Matches Dart VaultUuid.requireSafeId and Swift BundlePaths.requireSafeId.
        private val SAFE_ID_REGEX = Regex("^[a-z0-9][a-z0-9\\-_]{0,63}$")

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

        internal fun isSymlink(file: File): Boolean = try {
            Files.isSymbolicLink(file.toPath())
        } catch (_: Exception) {
            true
        }

        internal fun parseSafeId(raw: String): String? {
            val lower = raw.trim().lowercase()
            return if (SAFE_ID_REGEX.matches(lower)) lower else null
        }

        internal fun parsePairId(raw: String): Pair<String, String>? {
            val parts = raw.split(':')
            if (parts.size != 2) return null
            val first = parseSafeId(parts[0]) ?: return null
            val second = parseSafeId(parts[1]) ?: return null
            return first to second
        }

        internal fun hkdfSha512(
            ikm: ByteArray,
            info: ByteArray,
            outputLength: Int,
            salt: ByteArray = ByteArray(64),
        ): ByteArray {
            val effectiveSalt = if (salt.isEmpty()) ByteArray(64) else salt
            val extractMac = Mac.getInstance("HmacSHA512")
            extractMac.init(SecretKeySpec(effectiveSalt, "HmacSHA512"))
            val prk = extractMac.doFinal(ikm)
            try {
                val out = ByteArray(outputLength)
                val expandMac = Mac.getInstance("HmacSHA512")
                expandMac.init(SecretKeySpec(prk, "HmacSHA512"))
                var t = ByteArray(0)
                var offset = 0
                var counter = 1
                while (offset < outputLength) {
                    expandMac.reset()
                    expandMac.update(t)
                    expandMac.update(info)
                    expandMac.update(counter.toByte())
                    t = expandMac.doFinal()
                    val copyLen = min(t.size, outputLength - offset)
                    System.arraycopy(t, 0, out, offset, copyLen)
                    offset += copyLen
                    counter++
                }
                Arrays.fill(t, 0.toByte())
                return out
            } finally {
                Arrays.fill(prk, 0.toByte())
            }
        }

        internal fun openSealedBlob(sealed: ByteArray, key: ByteArray, aad: ByteArray): ByteArray {
            if (sealed.size < GCM_NONCE_SIZE + GCM_TAG_SIZE) {
                throw IllegalStateException("Sealed blob truncated.")
            }
            val nonce = sealed.copyOfRange(0, GCM_NONCE_SIZE)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(128, nonce))
            cipher.updateAAD(aad)
            return cipher.doFinal(sealed, GCM_NONCE_SIZE, sealed.size - GCM_NONCE_SIZE)
        }

        internal fun decryptTml2Stream(
            input: InputStream,
            fileLen: Long,
            expectedItemUuid: String,
            masterKey: ByteArray,
            output: OutputStream,
            isCanceled: () -> Boolean = { false },
        ) {
            var fileKey: ByteArray? = null
            var noncePrefix: ByteArray? = null
            try {
                if (isCanceled()) {
                    throw OperationCanceledException("Decryption canceled.")
                }
                if (fileLen < TML2_HEADER_SIZE + GCM_TAG_SIZE) {
                    throw IllegalStateException("Encrypted blob truncated.")
                }

                val buffered = if (input is BufferedInputStream) {
                    input
                } else {
                    BufferedInputStream(input, 64 * 1024)
                }

                val header = ByteArray(TML2_HEADER_SIZE)
                readFully(buffered, header, TML2_HEADER_SIZE)

                if (header[0] != 0x54.toByte() ||
                    header[1] != 0x4D.toByte() ||
                    header[2] != 0x4C.toByte() ||
                    header[3] != 0x32.toByte()
                ) {
                    throw IllegalStateException("Invalid TML2 magic header.")
                }
                if (header[4].toInt() != 2) {
                    throw IllegalStateException("Unsupported TML2 container version.")
                }
                for (i in 5..7) {
                    if (header[i] != 0.toByte()) {
                        throw IllegalStateException("Non-zero reserved TML2 header bytes.")
                    }
                }
                for (i in 36..47) {
                    if (header[i] != 0.toByte()) {
                        throw IllegalStateException("Non-zero reserved TML2 header bytes.")
                    }
                }

                val bb = ByteBuffer.wrap(header).order(ByteOrder.BIG_ENDIAN)
                val chunkSize = bb.getInt(8)
                val plaintextSize = bb.getLong(12)
                if (chunkSize < 64 ||
                    chunkSize > 4 * 1024 * 1024 ||
                    plaintextSize < 0L ||
                    plaintextSize > MAX_PLAINTEXT_SIZE
                ) {
                    throw IllegalStateException("Out-of-bounds TML2 header fields.")
                }

                val uuidBytes = header.copyOfRange(20, 36)
                val headerUuid = bytesToUuid(uuidBytes)
                if (headerUuid != expectedItemUuid.lowercase()) {
                    throw SecurityException("Encrypted blob UUID mismatch.")
                }

                val chunkCount = if (plaintextSize == 0L) {
                    1L
                } else {
                    ((plaintextSize - 1L) / chunkSize.toLong()) + 1L
                }
                val expectedSize = TML2_HEADER_SIZE.toLong() + plaintextSize + chunkCount * GCM_TAG_SIZE.toLong()
                if (fileLen != expectedSize) {
                    throw IllegalStateException("Encrypted blob length mismatch.")
                }

                fileKey = hkdfSha512(
                    ikm = masterKey,
                    info = "tamalock.v2.item:$headerUuid".toByteArray(Charsets.UTF_8),
                    outputLength = 32,
                )
                noncePrefix = hkdfSha512(
                    ikm = masterKey,
                    info = "tamalock.v2.item-nonce:$headerUuid".toByteArray(Charsets.UTF_8),
                    outputLength = 4,
                )

                val keySpec = SecretKeySpec(fileKey, "AES")
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                val nonce = ByteArray(GCM_NONCE_SIZE)
                val aad = ByteArray(25)
                System.arraycopy(noncePrefix, 0, nonce, 0, 4)
                System.arraycopy(uuidBytes, 0, aad, 0, 16)

                val blockBuf = ByteArray(chunkSize + GCM_TAG_SIZE)
                for (chunkIndex in 0L until chunkCount) {
                    if (isCanceled()) {
                        throw OperationCanceledException("Decryption canceled.")
                    }
                    val plainLen = if (plaintextSize == 0L) {
                        0
                    } else {
                        min(chunkSize.toLong(), plaintextSize - chunkIndex * chunkSize.toLong()).toInt()
                    }
                    val blockLen = plainLen + GCM_TAG_SIZE
                    readFully(buffered, blockBuf, blockLen)

                    putLongBigEndian(nonce, 4, chunkIndex)
                    putLongBigEndian(aad, 16, chunkIndex)
                    aad[24] = if (chunkIndex == chunkCount - 1L) 1 else 0

                    cipher.init(Cipher.DECRYPT_MODE, keySpec, GCMParameterSpec(128, nonce))
                    cipher.updateAAD(aad)
                    val plainChunk = cipher.doFinal(blockBuf, 0, blockLen)
                    try {
                        if (isCanceled()) {
                            throw OperationCanceledException("Decryption canceled.")
                        }
                        if (plainChunk.isNotEmpty()) {
                            output.write(plainChunk)
                        }
                    } finally {
                        Arrays.fill(plainChunk, 0.toByte())
                    }
                }
                output.flush()
            } finally {
                fileKey?.let { Arrays.fill(it, 0.toByte()) }
                noncePrefix?.let { Arrays.fill(it, 0.toByte()) }
            }
        }

        internal fun replayMetaLogFiles(
            boxId: String,
            masterKey: ByteArray,
            logFiles: List<File>,
        ): DecryptedBoxIndex {
            val normalizedBoxId = parseSafeId(boxId)
                ?: return DecryptedBoxIndex(emptyMap(), emptyMap())
            val sortedLogs = logFiles
                .filter { !isSymlink(it) && it.isFile && it.name.endsWith(".tmm") }
                .sortedBy { it.name.lowercase() }
                .take(MAX_META_LOG_FILES)

            val folderSlots = HashMap<String, LwwSlot<FolderEntry>>()
            val itemSlots = HashMap<String, LwwSlot<ItemEntry>>()

            for (logFile in sortedLogs) {
                val len = logFile.length()
                if (len <= 0L || len > MAX_META_LOG_BYTES) continue
                val deviceId = parseSafeId(logFile.name.removeSuffix(".tmm")) ?: continue

                var metaKey: ByteArray? = null
                var plainJsonBytes: ByteArray? = null
                try {
                    metaKey = hkdfSha512(
                        ikm = masterKey,
                        info = "tamalock.v2.meta:$deviceId".toByteArray(Charsets.UTF_8),
                        outputLength = 32,
                    )
                    val aad = "tamalock.v2.meta:$normalizedBoxId:$deviceId".toByteArray(Charsets.UTF_8)
                    plainJsonBytes = openSealedBlob(logFile.readBytes(), metaKey, aad)
                    val rootJson = JSONObject(String(plainJsonBytes, Charsets.UTF_8))
                    if (rootJson.optInt("version", -1) != 2) continue
                    val ops = rootJson.optJSONArray("ops") ?: continue

                    for (i in 0 until ops.length()) {
                        val op = ops.optJSONObject(i) ?: continue
                        applyMetaOp(op, folderSlots, itemSlots)
                    }
                } catch (_: Exception) {
                    // Skip unreadable/unauthenticated device logs cleanly.
                } finally {
                    metaKey?.let { Arrays.fill(it, 0.toByte()) }
                    plainJsonBytes?.let { Arrays.fill(it, 0.toByte()) }
                }
            }

            val activeFolders = LinkedHashMap<String, FolderEntry>()
            for ((id, slot) in folderSlots) {
                if (!slot.deleted && slot.value != null) {
                    activeFolders[id] = slot.value
                }
            }
            val activeItems = LinkedHashMap<String, ItemEntry>()
            for ((id, slot) in itemSlots) {
                if (!slot.deleted && slot.value != null) {
                    activeItems[id] = slot.value
                }
            }
            return DecryptedBoxIndex(folders = activeFolders, items = activeItems)
        }

        private fun applyMetaOp(
            op: JSONObject,
            folderSlots: MutableMap<String, LwwSlot<FolderEntry>>,
            itemSlots: MutableMap<String, LwwSlot<ItemEntry>>,
        ) {
            val kind = op.optString("kind", "")
            val targetId = parseSafeId(op.optString("targetId", "")) ?: return
            val tsObj = op.optJSONObject("ts") ?: return
            val ts = HlcTs(
                wallMs = tsObj.optLong("wallMs", 0L),
                counter = tsObj.optInt("counter", 0),
                deviceId = tsObj.optString("deviceId", "").lowercase(),
            )
            val payload = op.optJSONObject("payload") ?: JSONObject()

            when (kind) {
                "upsert_folder" -> {
                    val existing = folderSlots[targetId]
                    if (existing == null || ts > existing.ts) {
                        val parentId = payload.optString("parentFolderId", "")
                            .takeIf { it.isNotBlank() && !payload.isNull("parentFolderId") }
                            ?.let { parseSafeId(it) }
                        val name = payload.optString("name", "Folder").ifBlank { "Folder" }
                        folderSlots[targetId] = LwwSlot(
                            ts = ts,
                            value = FolderEntry(
                                id = targetId,
                                name = name,
                                parentFolderId = parentId,
                                updatedAtMs = ts.wallMs,
                            ),
                            deleted = false,
                        )
                    }
                }
                "delete_folder" -> {
                    val existing = folderSlots[targetId]
                    if (existing == null || ts > existing.ts) {
                        folderSlots[targetId] = LwwSlot(ts = ts, value = null, deleted = true)
                    }
                }
                "upsert_item" -> {
                    val existing = itemSlots[targetId]
                    if (existing == null || ts > existing.ts) {
                        val parentId = payload.optString("parentFolderId", "")
                            .takeIf { it.isNotBlank() && !payload.isNull("parentFolderId") }
                            ?.let { parseSafeId(it) }
                        val attachedToId = if (payload.has("attachedToItemId") && !payload.isNull("attachedToItemId")) {
                            payload.optString("attachedToItemId", "").trim().takeIf { it.isNotEmpty() }
                        } else {
                            null
                        }
                        val name = payload.optString("name", "item").ifBlank { "item" }
                        val mime = payload.optString("mimeType", "application/octet-stream")
                            .ifBlank { "application/octet-stream" }
                        val size = payload.optLong("sizeBytes", 0L).coerceAtLeast(0L)
                        val hasThumb = payload.optBoolean("hasThumbnail", false)
                        itemSlots[targetId] = LwwSlot(
                            ts = ts,
                            value = ItemEntry(
                                id = targetId,
                                name = name,
                                mimeType = mime,
                                sizeBytes = size,
                                parentFolderId = parentId,
                                hasThumbnail = hasThumb,
                                updatedAtMs = ts.wallMs,
                                attachedToItemId = attachedToId,
                            ),
                            deleted = false,
                        )
                    }
                }
                "delete_item" -> {
                    val existing = itemSlots[targetId]
                    if (existing == null || ts > existing.ts) {
                        itemSlots[targetId] = LwwSlot(ts = ts, value = null, deleted = true)
                    }
                }
            }
        }

        internal fun submitStreamTask(task: Runnable) {
            streamExecutor.execute(task)
        }

        internal fun searchRoots(ctx: Context): List<File> {
            val roots = ArrayList<File>(2)
            roots.add(File(ctx.noBackupFilesDir, "boxes"))
            val synced = AndroidSessionKeyHolder.syncedFolderRootPath
                ?: ctx.getSharedPreferences(AndroidPlatformBridge.PREFS_APP, Context.MODE_PRIVATE)
                    .getString(AndroidPlatformBridge.KEY_PREF_SYNCED_FOLDER_PATH, null)
            if (!synced.isNullOrBlank() && !synced.startsWith("content://")) {
                val dir = File(synced)
                if (!isSymlink(dir) && dir.isDirectory) roots.add(dir)
            }
            return roots
        }

        internal fun locateBundleDir(ctx: Context, boxId: String): File? {
            for (root in searchRoots(ctx)) {
                val candidate = File(root, "$boxId.tamalock")
                val manifest = File(candidate, "manifest.tml")
                if (!isSymlink(candidate) && candidate.isDirectory && !isSymlink(manifest) && manifest.isFile) {
                    return candidate
                }
            }
            return null
        }

        internal class PollablePipeOutputStream(
            private val fd: FileDescriptor,
            private val isCanceled: () -> Boolean,
            private val maxStallMs: Long = 30_000L,
        ) : OutputStream() {
            private val pollFds = arrayOf(
                StructPollfd().apply {
                    fd = this@PollablePipeOutputStream.fd
                    events = OsConstants.POLLOUT.toShort()
                },
            )
            private val errorMask = OsConstants.POLLERR or OsConstants.POLLHUP or OsConstants.POLLNVAL

            override fun write(b: Int) {
                write(byteArrayOf(b.toByte()), 0, 1)
            }

            override fun write(b: ByteArray, off: Int, len: Int) {
                if (off < 0 || len < 0 || off > b.size - len) {
                    throw IndexOutOfBoundsException("Invalid write bounds.")
                }
                if (len == 0) return
                var offset = off
                var remaining = len
                var lastProgressNs = System.nanoTime()
                while (remaining > 0) {
                    if (isCanceled()) {
                        throw OperationCanceledException("Decryption canceled.")
                    }
                    pollFds[0].revents = 0
                    val ready = try {
                        Os.poll(pollFds, 150)
                    } catch (e: ErrnoException) {
                        if (e.errno == OsConstants.EINTR || e.errno == OsConstants.EAGAIN) {
                            checkStall(lastProgressNs)
                            continue
                        }
                        throw IOException("Pipe poll failed: ${e.message}", e)
                    }
                    if (isCanceled()) {
                        throw OperationCanceledException("Decryption canceled.")
                    }
                    if (ready == 0) {
                        checkStall(lastProgressNs)
                        continue
                    }
                    val revents = pollFds[0].revents.toInt()
                    if ((revents and errorMask) != 0) {
                        throw IOException("Pipe closed.")
                    }
                    if ((revents and OsConstants.POLLOUT) == 0) {
                        checkStall(lastProgressNs)
                        continue
                    }
                    val slice = min(remaining, 4096)
                    val written = try {
                        Os.write(fd, b, offset, slice)
                    } catch (e: ErrnoException) {
                        if (e.errno == OsConstants.EINTR || e.errno == OsConstants.EAGAIN) {
                            checkStall(lastProgressNs)
                            continue
                        }
                        throw IOException("Pipe write failed: ${e.message}", e)
                    } catch (_: InterruptedIOException) {
                        checkStall(lastProgressNs)
                        continue
                    }
                    if (written > 0) {
                        offset += written
                        remaining -= written
                        lastProgressNs = System.nanoTime()
                    } else {
                        checkStall(lastProgressNs)
                    }
                }
            }

            private fun checkStall(lastProgressNs: Long) {
                val elapsedMs = (System.nanoTime() - lastProgressNs) / 1_000_000L
                if (elapsedMs >= maxStallMs) {
                    throw OperationCanceledException("Pipe write stalled.")
                }
            }
        }

        internal fun streamDecryptTml2ToPipe(
            boxId: String,
            encryptedFile: File,
            expectedItemUuid: String,
            masterKey: ByteArray,
            writeFd: ParcelFileDescriptor,
            signal: CancellationSignal?,
            extraCancelCheck: () -> Boolean = { false },
            onFinished: () -> Unit = {},
        ) {
            var closed = false
            val isCanceled = {
                signal?.isCanceled == true ||
                    !AndroidSessionKeyHolder.isUnlocked(boxId) ||
                    extraCancelCheck()
            }
            try {
                // Write through PollablePipeOutputStream(writeFd.fileDescriptor) so
                // writeFd stays single-owner for closeWithError() and pipe writes remain
                // interruptible on cancellation, revocation, lock, or stalled readers.
                val out = PollablePipeOutputStream(
                    fd = writeFd.fileDescriptor,
                    isCanceled = isCanceled,
                )
                FileInputStream(encryptedFile).use { input ->
                    decryptTml2Stream(
                        input = input,
                        fileLen = encryptedFile.length(),
                        expectedItemUuid = expectedItemUuid,
                        masterKey = masterKey,
                        output = out,
                        isCanceled = isCanceled,
                    )
                }
                if (isCanceled()) {
                    throw OperationCanceledException("Decryption revoked")
                }
                out.flush()
                writeFd.close()
                closed = true
            } catch (e: Exception) {
                if (!closed) {
                    val errorMessage = when {
                        !AndroidSessionKeyHolder.isUnlocked(boxId) -> "Box locked"
                        extraCancelCheck() -> "Drag canceled"
                        else -> e.message ?: "Decryption error"
                    }
                    try {
                        writeFd.closeWithError(errorMessage)
                        closed = true
                    } catch (_: Exception) {
                        try {
                            writeFd.close()
                        } catch (_: Exception) {
                        }
                        closed = true
                    }
                }
            } finally {
                if (!closed) {
                    try {
                        writeFd.closeWithError("Decryption aborted")
                    } catch (_: Exception) {
                        try {
                            writeFd.close()
                        } catch (_: Exception) {
                        }
                    }
                }
                Arrays.fill(masterKey, 0.toByte())
                onFinished()
            }
        }

        private fun readFully(input: BufferedInputStream, buf: ByteArray, len: Int) {
            var offset = 0
            while (offset < len) {
                val read = input.read(buf, offset, len - offset)
                if (read < 0) throw IllegalStateException("Unexpected EOF while reading TML2 stream.")
                offset += read
            }
        }

        private fun putLongBigEndian(dst: ByteArray, offset: Int, value: Long) {
            dst[offset] = (value ushr 56).toByte()
            dst[offset + 1] = (value ushr 48).toByte()
            dst[offset + 2] = (value ushr 40).toByte()
            dst[offset + 3] = (value ushr 32).toByte()
            dst[offset + 4] = (value ushr 24).toByte()
            dst[offset + 5] = (value ushr 16).toByte()
            dst[offset + 6] = (value ushr 8).toByte()
            dst[offset + 7] = value.toByte()
        }

        private fun bytesToUuid(bytes: ByteArray): String {
            val bb = ByteBuffer.wrap(bytes).order(ByteOrder.BIG_ENDIAN)
            return UUID(bb.long, bb.long).toString().lowercase()
        }
    }

    internal data class HlcTs(
        val wallMs: Long,
        val counter: Int,
        val deviceId: String,
    ) : Comparable<HlcTs> {
        override fun compareTo(other: HlcTs): Int {
            val w = wallMs.compareTo(other.wallMs)
            if (w != 0) return w
            val c = counter.compareTo(other.counter)
            if (c != 0) return c
            return deviceId.compareTo(other.deviceId)
        }
    }

    internal data class FolderEntry(
        val id: String,
        val name: String,
        val parentFolderId: String?,
        val updatedAtMs: Long,
    )

    internal data class ItemEntry(
        val id: String,
        val name: String,
        val mimeType: String,
        val sizeBytes: Long,
        val parentFolderId: String?,
        val hasThumbnail: Boolean,
        val updatedAtMs: Long,
        val attachedToItemId: String? = null,
    )

    internal data class DecryptedBoxIndex(
        val folders: Map<String, FolderEntry>,
        val items: Map<String, ItemEntry>,
    )

    private data class LwwSlot<T>(
        val ts: HlcTs,
        val value: T?,
        val deleted: Boolean,
    )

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
                add(Root.COLUMN_FLAGS, Root.FLAG_LOCAL_ONLY)
                add(Root.COLUMN_MIME_TYPES, "*/*")
                add(Root.COLUMN_ICON, R.mipmap.ic_launcher)
            }
        }
        return cursor
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor {
        val cols = projection ?: DEFAULT_DOCUMENT_PROJECTION
        val cursor = MatrixCursor(cols)
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable.")

        when {
            documentId.startsWith(PREFIX_BOX) -> {
                val boxId = parseSafeId(documentId.removePrefix(PREFIX_BOX))
                    ?: throw FileNotFoundException("Invalid box document ID.")
                val boxName = resolveBoxDisplayName(ctx, boxId)
                addDirectoryRow(cursor, documentId, boxName, 0L)
            }
            documentId.startsWith(PREFIX_FOLDER) -> {
                val (boxId, folderId) = parsePairId(documentId.removePrefix(PREFIX_FOLDER))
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
                val (boxId, itemId) = parsePairId(documentId.removePrefix(PREFIX_ITEM))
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
                boxId = parseSafeId(parentDocumentId.removePrefix(PREFIX_BOX)) ?: return cursor
                parentFolderId = null
            }
            parentDocumentId.startsWith(PREFIX_FOLDER) -> {
                val pair = parsePairId(parentDocumentId.removePrefix(PREFIX_FOLDER)) ?: return cursor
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
        val (boxId, itemId) = parsePairId(documentId.removePrefix(PREFIX_ITEM))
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
        if (isSymlink(itemsDir) || isSymlink(encryptedFile) || !encryptedFile.isFile) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted item blob not found.")
        }

        val pipe = ParcelFileDescriptor.createReliablePipe()
        val readSide = pipe[0]
        val writeSide = pipe[1]

        try {
            streamExecutor.execute {
                streamDecryptTml2ToPipe(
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
        val (boxId, itemId) = parsePairId(documentId.removePrefix(PREFIX_ITEM))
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
        if (isSymlink(thumbsDir) ||
            isSymlink(thumbFile) ||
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
                    thumbKey = hkdfSha512(
                        ikm = masterKey,
                        info = "tamalock.v2.thumb:$itemId".toByteArray(Charsets.UTF_8),
                        outputLength = 32,
                    )
                    val sealed = thumbFile.readBytes()
                    plaintext = openSealedBlob(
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
                    val out = PollablePipeOutputStream(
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

    private fun addItemRow(cursor: MatrixCursor, boxId: String, item: ItemEntry) {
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
                if (isSymlink(child) || !child.isDirectory || !child.name.endsWith(".tamalock")) continue
                val manifest = File(child, "manifest.tml")
                if (isSymlink(manifest) || !manifest.isFile) continue
                val boxId = parseSafeId(child.name.removeSuffix(".tamalock")) ?: continue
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

    private fun loadBoxIndexIfUnlocked(ctx: Context, boxId: String): DecryptedBoxIndex? {
        val masterKey = AndroidSessionKeyHolder.copyMasterKey(boxId) ?: return null
        try {
            val bundleDir = locateBundleDir(ctx, boxId) ?: return DecryptedBoxIndex(emptyMap(), emptyMap())
            val metaDir = File(bundleDir, "meta")
            if (isSymlink(metaDir) || !metaDir.isDirectory) {
                return DecryptedBoxIndex(emptyMap(), emptyMap())
            }
            val files = metaDir.listFiles()?.toList() ?: return DecryptedBoxIndex(emptyMap(), emptyMap())
            return replayMetaLogFiles(boxId, masterKey, files)
        } finally {
            Arrays.fill(masterKey, 0.toByte())
        }
    }
}
