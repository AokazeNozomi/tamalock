package com.aokazenozomi.tamalock.crypto

import java.util.Arrays

/**
 * Process-local, strictly RAM-only session key & box metadata registry shared
 * between [AndroidPlatformBridge] and [TamalockDocumentsProvider].
 *
 * Keys are defensively copied on ingress and egress and explicitly zeroized on
 * every lock / overwrite / clear operation. Nothing is ever persisted to disk.
 */
object AndroidSessionKeyHolder {
    private const val MASTER_KEY_BYTES = 32

    data class BoxMetadata(
        val id: String,
        val name: String,
    )

    private val lock = Any()
    private val masterKeysByBoxId = LinkedHashMap<String, ByteArray>()
    private val knownBoxesById = LinkedHashMap<String, BoxMetadata>()

    @Volatile
    var syncedFolderRootPath: String? = null

    fun normalizeBoxId(boxId: String): String = boxId.trim().lowercase()

    fun unlock(boxId: String, boxName: String, masterKeyBytes: ByteArray) {
        require(masterKeyBytes.size == MASTER_KEY_BYTES) {
            "Master key must be exactly $MASTER_KEY_BYTES bytes."
        }
        val canonicalId = normalizeBoxId(boxId)
        require(canonicalId.isNotEmpty()) { "boxId must not be empty." }

        val copy = masterKeyBytes.copyOf()
        synchronized(lock) {
            masterKeysByBoxId.remove(canonicalId)?.let { Arrays.fill(it, 0.toByte()) }
            masterKeysByBoxId[canonicalId] = copy
            val cleanName = boxName.trim().ifEmpty { knownBoxesById[canonicalId]?.name ?: "Box" }
            knownBoxesById[canonicalId] = BoxMetadata(id = canonicalId, name = cleanName)
        }
    }

    /**
     * Returns a fresh defensive copy of the box's 32-byte Master Key if currently
     * unlocked, or `null` if locked. Callers MUST zeroize the returned array in
     * a `finally` block.
     */
    fun copyMasterKey(boxId: String): ByteArray? {
        val canonicalId = normalizeBoxId(boxId)
        synchronized(lock) {
            return masterKeysByBoxId[canonicalId]?.copyOf()
        }
    }

    fun isUnlocked(boxId: String): Boolean {
        val canonicalId = normalizeBoxId(boxId)
        synchronized(lock) {
            return masterKeysByBoxId.containsKey(canonicalId)
        }
    }

    fun listUnlockedBoxIds(): List<String> = synchronized(lock) {
        masterKeysByBoxId.keys.toList()
    }

    fun lock(boxId: String) {
        val canonicalId = normalizeBoxId(boxId)
        synchronized(lock) {
            masterKeysByBoxId.remove(canonicalId)?.let { Arrays.fill(it, 0.toByte()) }
        }
    }

    fun lockAll() {
        synchronized(lock) {
            for (key in masterKeysByBoxId.values) {
                Arrays.fill(key, 0.toByte())
            }
            masterKeysByBoxId.clear()
        }
    }

    fun syncDomains(boxes: List<BoxMetadata>) {
        synchronized(lock) {
            val updated = LinkedHashMap<String, BoxMetadata>()
            for (box in boxes) {
                val id = normalizeBoxId(box.id)
                if (id.isEmpty()) continue
                val cleanName = box.name.trim().ifEmpty { "Box" }
                updated[id] = BoxMetadata(id = id, name = cleanName)
            }
            // Preserve metadata for any still-unlocked boxes not yet in the list.
            for (unlockedId in masterKeysByBoxId.keys) {
                if (!updated.containsKey(unlockedId)) {
                    knownBoxesById[unlockedId]?.let { updated[unlockedId] = it }
                }
            }
            knownBoxesById.clear()
            knownBoxesById.putAll(updated)
        }
    }

    fun listKnownBoxes(): List<BoxMetadata> = synchronized(lock) {
        knownBoxesById.values.toList()
    }

    fun getBoxName(boxId: String): String? {
        val canonicalId = normalizeBoxId(boxId)
        synchronized(lock) {
            return knownBoxesById[canonicalId]?.name
        }
    }

    internal fun resetForTesting() {
        synchronized(lock) {
            for (key in masterKeysByBoxId.values) {
                Arrays.fill(key, 0.toByte())
            }
            masterKeysByBoxId.clear()
            knownBoxesById.clear()
            syncedFolderRootPath = null
        }
    }
}
