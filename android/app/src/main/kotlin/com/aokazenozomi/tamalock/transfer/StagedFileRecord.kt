package com.aokazenozomi.tamalock.transfer

import com.aokazenozomi.tamalock.HostStagedImportFile

/**
 * Typed Android-internal representation of a file staged inside
 * `noBackupFilesDir/import_staging/`, replacing loose `Map<String, Any?>`
 * records before mapping to Pigeon [HostStagedImportFile] or legacy
 * MethodChannel payloads (`share_target` / `desktop_drop`).
 */
internal data class StagedFileRecord(
    val path: String,
    val name: String,
    val kind: String,
    val mimeType: String,
    val assetId: String? = null,
    val width: Int? = null,
    val height: Int? = null,
    val durationSeconds: Double? = null,
    val thumbnailBytes: ByteArray? = null,
    val deleteAfterImport: Boolean = true,
) {
    fun toHostStagedImportFile(): HostStagedImportFile = HostStagedImportFile(
        path = path,
        name = name,
        kind = kind,
        mimeType = mimeType,
        assetId = assetId,
        width = width?.toLong(),
        height = height?.toLong(),
        durationSeconds = durationSeconds,
        thumbnailBytes = thumbnailBytes,
        deleteAfterImport = deleteAfterImport,
    )

    fun toChannelMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        map["path"] = path
        map["name"] = name
        map["kind"] = kind
        map["mimeType"] = mimeType
        if (assetId != null) map["assetId"] = assetId
        if (width != null) map["width"] = width
        if (height != null) map["height"] = height
        if (durationSeconds != null) map["durationSeconds"] = durationSeconds
        if (thumbnailBytes != null) map["thumbnailBytes"] = thumbnailBytes
        map["deleteAfterImport"] = deleteAfterImport
        return map
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is StagedFileRecord) return false
        return path == other.path &&
            name == other.name &&
            kind == other.kind &&
            mimeType == other.mimeType &&
            assetId == other.assetId &&
            width == other.width &&
            height == other.height &&
            durationSeconds == other.durationSeconds &&
            thumbnailBytes.contentEquals(other.thumbnailBytes) &&
            deleteAfterImport == other.deleteAfterImport
    }

    override fun hashCode(): Int {
        var result = path.hashCode()
        result = 31 * result + name.hashCode()
        result = 31 * result + kind.hashCode()
        result = 31 * result + mimeType.hashCode()
        result = 31 * result + (assetId?.hashCode() ?: 0)
        result = 31 * result + (width ?: 0)
        result = 31 * result + (height ?: 0)
        result = 31 * result + (durationSeconds?.hashCode() ?: 0)
        result = 31 * result + (thumbnailBytes?.contentHashCode() ?: 0)
        result = 31 * result + deleteAfterImport.hashCode()
        return result
    }
}
