package com.aokazenozomi.tamalock

import android.content.ContentProvider
import android.content.ContentValues
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.crypto.TamalockVaultCrypto
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
import java.io.File
import java.io.FileNotFoundException
import java.security.SecureRandom
import java.util.Arrays
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.ExecutorService
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * RAM-only registry mapping short-lived 256-bit random drag tokens to unlocked
 * Tamalock items so Android cross-app drag-and-drop streams decrypted bytes
 * strictly over reliable pipes with **zero plaintext written to disk**.
 */
object TamalockDragTokenRegistry {
    const val MAX_ACTIVE_SESSIONS = 16
    const val MAX_TOKENS_PER_SESSION = 64
    const val MAX_TOTAL_TOKENS = 256
    const val MAX_OPENS_PER_TOKEN = 4
    const val TOKEN_TTL_MS = 120_000L

    private val TOKEN_HEX_REGEX = Regex("^[0-9a-f]{64}$")
    private val MIME_REGEX = Regex("^[a-z0-9!#\\$&^_.+-]+/[a-z0-9!#\\$&^_.+-]+$")
    private val DEFAULT_MIME = "application/octet-stream"
    private val rng = SecureRandom()

    data class DragItemSpec(
        val itemId: String,
        val displayName: String,
        val mimeType: String,
        val sizeBytes: Long,
    )

    data class DragTokenEntry(
        val token: String,
        val dragId: String,
        val boxId: String,
        val itemId: String,
        val displayName: String,
        val mimeType: String,
        val sizeBytes: Long,
        val expiresAtMs: Long,
    )

    class ActiveDragPipe(
        val token: String,
        val dragId: String,
        val boxId: String,
        val canceled: AtomicBoolean = AtomicBoolean(false),
    )

    private val lock = Any()
    private val entriesByToken = LinkedHashMap<String, DragTokenEntry>()
    private val openCountsByToken = HashMap<String, Int>()
    private val activePipes = HashSet<ActiveDragPipe>()

    internal fun sanitizeMimeType(raw: String?): String {
        if (raw.isNullOrBlank()) return DEFAULT_MIME
        val trimmed = raw.trim().lowercase()
        if (trimmed.length > 127 || trimmed.any { it.code < 0x21 || it.code == 0x7F }) {
            return DEFAULT_MIME
        }
        return if (MIME_REGEX.matches(trimmed)) trimmed else DEFAULT_MIME
    }

    fun registerSession(
        dragId: String,
        boxId: String,
        items: List<DragItemSpec>,
        nowMs: Long = System.currentTimeMillis(),
    ): List<DragTokenEntry> {
        val cleanDragId = dragId.trim()
        if (cleanDragId.isEmpty()) return emptyList()
        val canonicalBoxId = TamalockVaultCrypto.parseSafeId(boxId) ?: return emptyList()
        if (!AndroidSessionKeyHolder.isUnlocked(canonicalBoxId)) return emptyList()
        if (items.isEmpty() || items.size > MAX_TOKENS_PER_SESSION) return emptyList()

        val validated = ArrayList<DragItemSpec>(items.size)
        for (item in items) {
            val safeItemId = TamalockVaultCrypto.parseSafeId(item.itemId) ?: continue
            val safeName = MediaMetadataHelper.sanitizeFileName(item.displayName, fallbackPrefix = "item")
            val safeMime = sanitizeMimeType(item.mimeType)
            val safeSize = item.sizeBytes.coerceAtLeast(0L)
            validated.add(
                DragItemSpec(
                    itemId = safeItemId,
                    displayName = safeName,
                    mimeType = safeMime,
                    sizeBytes = safeSize,
                ),
            )
        }
        if (validated.isEmpty()) return emptyList()

        val expiresAtMs = nowMs + TOKEN_TTL_MS
        val created = ArrayList<DragTokenEntry>(validated.size)
        val expiredPipes: List<ActiveDragPipe>
        synchronized(lock) {
            expiredPipes = evictExpiredLocked(nowMs)

            val activeSessions = entriesByToken.values.mapTo(HashSet()) { it.dragId }
            if (cleanDragId in activeSessions ||
                activeSessions.size >= MAX_ACTIVE_SESSIONS ||
                entriesByToken.size + validated.size > MAX_TOTAL_TOKENS
            ) {
                created.clear()
            } else {
                for (spec in validated) {
                    val token = generateTokenLocked()
                    val entry = DragTokenEntry(
                        token = token,
                        dragId = cleanDragId,
                        boxId = canonicalBoxId,
                        itemId = spec.itemId,
                        displayName = spec.displayName,
                        mimeType = spec.mimeType,
                        sizeBytes = spec.sizeBytes,
                        expiresAtMs = expiresAtMs,
                    )
                    entriesByToken[token] = entry
                    openCountsByToken[token] = 0
                    created.add(entry)
                }
            }
        }
        abortPipes(expiredPipes)
        return created
    }

    fun resolveValidToken(
        token: String?,
        nowMs: Long = System.currentTimeMillis(),
    ): DragTokenEntry? {
        if (token == null || !TOKEN_HEX_REGEX.matches(token)) return null
        val entry: DragTokenEntry?
        var expiredPipeList: List<ActiveDragPipe> = emptyList()
        synchronized(lock) {
            val found = entriesByToken[token] ?: return null
            if (nowMs >= found.expiresAtMs) {
                entriesByToken.remove(token)
                openCountsByToken.remove(token)
                expiredPipeList = drainMatchingPipesLocked { it.token == token }
                entry = null
            } else {
                entry = found
            }
        }
        if (expiredPipeList.isNotEmpty()) {
            abortPipes(expiredPipeList)
        }
        val valid = entry ?: return null
        return if (AndroidSessionKeyHolder.isUnlocked(valid.boxId)) valid else null
    }

    /**
     * Atomically validates [token] and consumes one open slot against
     * [MAX_OPENS_PER_TOKEN] so a receiving app cannot exhaust pipe FDs or
     * worker threads by repeatedly calling `openFile()`.
     */
    fun consumeOpenBudget(
        token: String?,
        nowMs: Long = System.currentTimeMillis(),
    ): DragTokenEntry? {
        if (token == null || !TOKEN_HEX_REGEX.matches(token)) return null
        val entry: DragTokenEntry?
        var expiredPipeList: List<ActiveDragPipe> = emptyList()
        synchronized(lock) {
            val found = entriesByToken[token] ?: return null
            if (nowMs >= found.expiresAtMs) {
                entriesByToken.remove(token)
                openCountsByToken.remove(token)
                expiredPipeList = drainMatchingPipesLocked { it.token == token }
                entry = null
            } else {
                val opens = openCountsByToken[token] ?: 0
                if (!AndroidSessionKeyHolder.isUnlocked(found.boxId) || opens >= MAX_OPENS_PER_TOKEN) {
                    entry = null
                } else {
                    openCountsByToken[token] = opens + 1
                    entry = found
                }
            }
        }
        if (expiredPipeList.isNotEmpty()) {
            abortPipes(expiredPipeList)
        }
        return entry
    }

    fun registerActivePipe(pipe: ActiveDragPipe): Boolean {
        synchronized(lock) {
            if (!entriesByToken.containsKey(pipe.token) ||
                !AndroidSessionKeyHolder.isUnlocked(pipe.boxId)
            ) {
                return false
            }
            activePipes.add(pipe)
            return true
        }
    }

    fun unregisterActivePipe(pipe: ActiveDragPipe) {
        synchronized(lock) {
            activePipes.remove(pipe)
        }
    }

    fun isTokenActive(
        token: String?,
        nowMs: Long = System.currentTimeMillis(),
    ): Boolean = resolveValidToken(token, nowMs) != null

    fun revokeSession(dragId: String) {
        val toAbort: List<ActiveDragPipe>
        synchronized(lock) {
            val removedTokens = entriesByToken.entries
                .filter { it.value.dragId == dragId }
                .map { it.key }
            for (token in removedTokens) {
                entriesByToken.remove(token)
                openCountsByToken.remove(token)
            }
            toAbort = drainMatchingPipesLocked { it.dragId == dragId }
        }
        abortPipes(toAbort)
    }

    fun revokeForBox(boxId: String): Set<String> {
        val canonical = AndroidSessionKeyHolder.normalizeBoxId(boxId)
        val revokedDragIds = LinkedHashSet<String>()
        val toAbort: List<ActiveDragPipe>
        synchronized(lock) {
            val it = entriesByToken.entries.iterator()
            while (it.hasNext()) {
                val entry = it.next()
                if (entry.value.boxId == canonical) {
                    revokedDragIds.add(entry.value.dragId)
                    openCountsByToken.remove(entry.key)
                    it.remove()
                }
            }
            toAbort = drainMatchingPipesLocked { it.boxId == canonical }
            for (pipe in toAbort) {
                revokedDragIds.add(pipe.dragId)
            }
        }
        abortPipes(toAbort)
        return revokedDragIds
    }

    fun revokeAll(): Set<String> {
        val revokedDragIds = LinkedHashSet<String>()
        val toAbort: List<ActiveDragPipe>
        synchronized(lock) {
            for (entry in entriesByToken.values) {
                revokedDragIds.add(entry.dragId)
            }
            entriesByToken.clear()
            openCountsByToken.clear()
            toAbort = activePipes.toList()
            for (pipe in toAbort) {
                revokedDragIds.add(pipe.dragId)
            }
            activePipes.clear()
        }
        abortPipes(toAbort)
        return revokedDragIds
    }

    private fun drainMatchingPipesLocked(
        predicate: (ActiveDragPipe) -> Boolean,
    ): List<ActiveDragPipe> {
        val matched = ArrayList<ActiveDragPipe>()
        val it = activePipes.iterator()
        while (it.hasNext()) {
            val pipe = it.next()
            if (predicate(pipe)) {
                matched.add(pipe)
                it.remove()
            }
        }
        return matched
    }

    private fun abortPipes(pipes: List<ActiveDragPipe>) {
        // Flip the cooperative cancel flag only; the stream worker owns writeFd
        // and closes/reports error cleanly without cross-thread FD-reuse races.
        for (pipe in pipes) {
            pipe.canceled.set(true)
        }
    }

    private fun evictExpiredLocked(nowMs: Long): List<ActiveDragPipe> {
        val expiredTokens = entriesByToken.entries
            .filter { nowMs >= it.value.expiresAtMs }
            .map { it.key }
            .toSet()
        for (token in expiredTokens) {
            entriesByToken.remove(token)
            openCountsByToken.remove(token)
        }
        if (expiredTokens.isEmpty()) return emptyList()
        return drainMatchingPipesLocked { it.token in expiredTokens }
    }

    private fun generateTokenLocked(): String {
        val bytes = ByteArray(32)
        val hex = CharArray(64)
        val digits = "0123456789abcdef".toCharArray()
        while (true) {
            rng.nextBytes(bytes)
            for (i in bytes.indices) {
                val v = bytes[i].toInt() and 0xFF
                hex[i * 2] = digits[v ushr 4]
                hex[i * 2 + 1] = digits[v and 0x0F]
            }
            val candidate = String(hex)
            if (!entriesByToken.containsKey(candidate)) {
                Arrays.fill(bytes, 0.toByte())
                return candidate
            }
        }
    }

    internal fun resetForTesting() {
        val toAbort: List<ActiveDragPipe>
        synchronized(lock) {
            entriesByToken.clear()
            openCountsByToken.clear()
            toAbort = activePipes.toList()
            activePipes.clear()
        }
        abortPipes(toAbort)
    }
}

/**
 * Non-exported, temporary-grant-only [ContentProvider] serving Android
 * cross-app drag-and-drop `content://<pkg>.dragprovider/item/<token>` URIs.
 *
 * Uses a dedicated bounded stream executor isolated from SAF
 * [TamalockDocumentsProvider] and decrypts `.tmi` blobs on the fly through
 * [ParcelFileDescriptor.createReliablePipe] with zero plaintext written to disk.
 */
class TamalockDragContentProvider : ContentProvider() {

    companion object {
        private val dragStreamExecutor: ExecutorService = ThreadPoolExecutor(
            4,
            4,
            30L,
            TimeUnit.SECONDS,
            ArrayBlockingQueue(8),
            { r ->
                Thread(r, "tamalock-drag-stream").apply { isDaemon = true }
            },
            ThreadPoolExecutor.AbortPolicy(),
        ).apply {
            allowCoreThreadTimeOut(true)
        }
    }

    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val cols = projection ?: arrayOf(
            OpenableColumns.DISPLAY_NAME,
            OpenableColumns.SIZE,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val cursor = MatrixCursor(cols)
        val token = extractToken(uri) ?: return cursor
        val entry = TamalockDragTokenRegistry.resolveValidToken(token) ?: return cursor

        val row = cursor.newRow()
        for (col in cols) {
            when (col) {
                OpenableColumns.DISPLAY_NAME -> row.add(entry.displayName)
                OpenableColumns.SIZE -> row.add(entry.sizeBytes)
                DocumentsContract.Document.COLUMN_MIME_TYPE -> row.add(entry.mimeType)
                else -> row.add(null)
            }
        }
        return cursor
    }

    override fun getType(uri: Uri): String? {
        val token = extractToken(uri) ?: return null
        return TamalockDragTokenRegistry.resolveValidToken(token)?.mimeType
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor =
        openFileInternal(uri, mode, null)

    override fun openFile(
        uri: Uri,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor = openFileInternal(uri, mode, signal)

    private fun openFileInternal(
        uri: Uri,
        mode: String,
        signal: CancellationSignal?,
    ): ParcelFileDescriptor {
        if (mode != "r") {
            throw SecurityException("Read-only drag provider.")
        }
        val ctx = context ?: throw FileNotFoundException("Provider context unavailable.")
        val token = extractToken(uri) ?: throw FileNotFoundException("Invalid drag URI.")
        val entry = TamalockDragTokenRegistry.consumeOpenBudget(token)
            ?: throw FileNotFoundException("Drag token expired, revoked, or open limit reached.")

        val masterKey = AndroidSessionKeyHolder.copyMasterKey(entry.boxId)
            ?: throw SecurityException("Box is locked.")

        val bundleDir = TamalockDocumentsProvider.locateBundleDir(ctx, entry.boxId)
        if (bundleDir == null) {
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Encrypted box bundle not found.")
        }
        val itemsDir = File(bundleDir, "items")
        val encryptedFile = File(itemsDir, "${entry.itemId}.tmi")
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
        val activePipe = TamalockDragTokenRegistry.ActiveDragPipe(
            token = token,
            dragId = entry.dragId,
            boxId = entry.boxId,
        )
        if (!TamalockDragTokenRegistry.registerActivePipe(activePipe)) {
            closeQuietly(readSide)
            closeQuietly(writeSide)
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Drag token expired or revoked.")
        }

        try {
            dragStreamExecutor.execute {
                TamalockVaultCrypto.streamDecryptTml2ToPipe(
                    boxId = entry.boxId,
                    encryptedFile = encryptedFile,
                    expectedItemUuid = entry.itemId,
                    masterKey = masterKey,
                    writeFd = writeSide,
                    signal = signal,
                    extraCancelCheck = {
                        activePipe.canceled.get() || !TamalockDragTokenRegistry.isTokenActive(token)
                    },
                    onFinished = { TamalockDragTokenRegistry.unregisterActivePipe(activePipe) },
                )
            }
        } catch (_: RejectedExecutionException) {
            TamalockDragTokenRegistry.unregisterActivePipe(activePipe)
            closeQuietly(readSide)
            closeQuietly(writeSide)
            Arrays.fill(masterKey, 0.toByte())
            throw FileNotFoundException("Too many concurrent drag streams.")
        }

        return readSide
    }

    private fun closeQuietly(fd: ParcelFileDescriptor) {
        try {
            fd.close()
        } catch (_: Exception) {
        }
    }

    override fun insert(uri: Uri, values: ContentValues?): Uri? {
        throw UnsupportedOperationException("Read-only drag provider.")
    }

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int {
        throw UnsupportedOperationException("Read-only drag provider.")
    }

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int {
        throw UnsupportedOperationException("Read-only drag provider.")
    }

    private fun extractToken(uri: Uri): String? {
        val ctx = context ?: return null
        val expectedAuthority = "${ctx.packageName}.dragprovider"
        if (uri.scheme != "content" || uri.authority != expectedAuthority) return null
        val segments = uri.pathSegments ?: return null
        if (segments.size != 2 || segments[0] != "item") return null
        return segments[1]
    }
}
