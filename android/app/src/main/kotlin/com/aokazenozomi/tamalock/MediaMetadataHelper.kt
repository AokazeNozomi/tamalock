package com.aokazenozomi.tamalock

import android.content.ContentResolver
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.Arrays
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Stages imported files from Android `ContentResolver` URIs into private
 * `noBackupFilesDir/import_staging/`, sanitizes untrusted display names,
 * classifies Tamalock item kinds/MIME types, and extracts bounded 480px JPEG
 * thumbnails, EXIF dimensions, and media durations.
 */
object MediaMetadataHelper {
    const val MAX_THUMBNAIL_DIMENSION = 480
    private const val STREAM_BUFFER_BYTES = 64 * 1024
    private const val THUMB_JPEG_QUALITY = 82
    private const val MAX_FILENAME_LENGTH = 180

    private val COMIC_EXTENSIONS = setOf("cbz", "cbr", "cb7", "pdf")
    private val PHOTO_EXTENSIONS = setOf(
        "jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp", "avif", "dng", "tif", "tiff",
    )
    private val VIDEO_EXTENSIONS = setOf(
        "mp4", "m4v", "mov", "mkv", "webm", "avi", "ts", "m2ts", "3gp", "mpeg", "mpg",
    )
    private val AUDIO_EXTENSIONS = setOf(
        "mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "alac", "aiff", "aif", "wma",
    )

    private val MIME_BY_EXTENSION = mapOf(
        "jpg" to "image/jpeg",
        "jpeg" to "image/jpeg",
        "png" to "image/png",
        "webp" to "image/webp",
        "heic" to "image/heic",
        "heif" to "image/heif",
        "gif" to "image/gif",
        "bmp" to "image/bmp",
        "avif" to "image/avif",
        "tif" to "image/tiff",
        "tiff" to "image/tiff",
        "dng" to "image/x-adobe-dng",
        "mp4" to "video/mp4",
        "m4v" to "video/x-m4v",
        "mov" to "video/quicktime",
        "mkv" to "video/x-matroska",
        "webm" to "video/webm",
        "avi" to "video/x-msvideo",
        "3gp" to "video/3gpp",
        "ts" to "video/mp2t",
        "m2ts" to "video/mp2t",
        "mp3" to "audio/mpeg",
        "m4a" to "audio/mp4",
        "aac" to "audio/aac",
        "flac" to "audio/flac",
        "wav" to "audio/wav",
        "ogg" to "audio/ogg",
        "opus" to "audio/opus",
        "aiff" to "audio/aiff",
        "aif" to "audio/aiff",
        "pdf" to "application/pdf",
        "cbz" to "application/vnd.comicbook+zip",
        "cbr" to "application/vnd.comicbook-rar",
        "cb7" to "application/x-cb7",
        "txt" to "text/plain",
        "md" to "text/markdown",
        "json" to "application/json",
        "srt" to "application/x-subrip",
        "vtt" to "text/vtt",
        "ass" to "text/x-ssa",
        "zip" to "application/zip",
    )

    /**
     * Strips path separators, traversal segments (`..`), NUL/control characters,
     * and overly long stems so staged filenames can never escape staging dirs.
     */
    fun sanitizeFileName(rawName: String?, fallbackPrefix: String = "item"): String {
        if (rawName.isNullOrBlank()) return "$fallbackPrefix.bin"

        // Take only the last path segment if a provider returned a slash-separated path.
        val lastSegment = rawName
            .replace('\\', '/')
            .substringAfterLast('/')
            .replace("\u0000", "")

        val cleaned = buildString(lastSegment.length) {
            for (ch in lastSegment) {
                when {
                    ch.code < 0x20 || ch.code == 0x7F -> continue
                    ch == '/' || ch == '\\' || ch == ':' || ch == '*' ||
                        ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|' -> append('_')
                    else -> append(ch)
                }
            }
        }.trim().trim('.')

        if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") {
            return "$fallbackPrefix.bin"
        }

        // Prevent hidden traversal or repeated dot tricks like "..foo".
        val noTraversal = cleaned.replace(Regex("\\.{2,}"), ".")
            .trim('.')
            .trim()
        if (noTraversal.isEmpty()) return "$fallbackPrefix.bin"

        if (noTraversal.length <= MAX_FILENAME_LENGTH) return noTraversal

        val dotIdx = noTraversal.lastIndexOf('.')
        return if (dotIdx > 0 && noTraversal.length - dotIdx <= 16) {
            val ext = noTraversal.substring(dotIdx)
            val stemMax = (MAX_FILENAME_LENGTH - ext.length).coerceAtLeast(1)
            noTraversal.substring(0, stemMax) + ext
        } else {
            noTraversal.substring(0, MAX_FILENAME_LENGTH)
        }
    }

    /**
     * Classifies a file into Tamalock's canonical `VaultItemKind` wire string:
     * `"photo"`, `"video"`, `"audio"`, `"comic"`, or `"file"`.
     */
    fun classifyKind(mimeType: String?, fileName: String?): String {
        val ext = fileExtension(fileName)
        val mime = mimeType?.trim()?.lowercase().orEmpty()

        if (ext in COMIC_EXTENSIONS ||
            mime == "application/pdf" ||
            mime == "application/vnd.comicbook+zip" ||
            mime == "application/vnd.comicbook-rar" ||
            mime == "application/x-cbz" ||
            mime == "application/x-cbr" ||
            mime == "application/x-cb7"
        ) {
            return "comic"
        }
        if (mime.startsWith("image/") || ext in PHOTO_EXTENSIONS) {
            return "photo"
        }
        if (mime.startsWith("video/") || ext in VIDEO_EXTENSIONS) {
            return "video"
        }
        if (mime.startsWith("audio/") || ext in AUDIO_EXTENSIONS) {
            return "audio"
        }
        return "file"
    }

    fun inferMimeType(fileName: String?, contentMimeType: String?): String {
        val normalized = contentMimeType?.trim()?.lowercase().orEmpty()
        if (normalized.isNotEmpty() &&
            normalized != "application/octet-stream" &&
            normalized != "*/*"
        ) {
            return normalized
        }
        val ext = fileExtension(fileName)
        return MIME_BY_EXTENSION[ext] ?: "application/octet-stream"
    }

    fun computeBoundedThumbnailSize(
        width: Int,
        height: Int,
        maxDim: Int = MAX_THUMBNAIL_DIMENSION,
    ): Pair<Int, Int> {
        if (width <= 0 || height <= 0) return 0 to 0
        val longest = max(width, height)
        if (longest <= maxDim) return width to height
        val scale = maxDim.toDouble() / longest.toDouble()
        val outW = (width * scale).roundToInt().coerceAtLeast(1)
        val outH = (height * scale).roundToInt().coerceAtLeast(1)
        return outW to outH
    }

    /**
     * Validates that an incoming import/share URI is strictly a `content://` URI
     * belonging to an external provider (never `file://` and never Tamalock's own
     * authorities such as `.fileprovider` or `.documents`).
     */
    fun isSafeExternalContentUri(context: Context, uri: Uri): Boolean =
        isSafeExternalContentUri(context.packageName, uri.scheme, uri.authority)

    internal fun isSafeExternalContentUri(
        packageName: String,
        scheme: String?,
        authority: String?,
    ): Boolean {
        if (scheme != ContentResolver.SCHEME_CONTENT) return false
        if (authority.isNullOrBlank()) return false
        val normalizedAuthority = authority.trim().lowercase()
        val normalizedPackage = packageName.trim().lowercase()
        if (normalizedAuthority.contains('@')) return false
        val hostPart = normalizedAuthority.substringBefore(':')
        if (hostPart == normalizedPackage) return false
        if (hostPart.startsWith("$normalizedPackage.")) return false
        return true
    }

    internal fun sanitizeExtension(fileName: String?): String {
        if (fileName.isNullOrBlank()) return ""
        val dot = fileName.lastIndexOf('.')
        if (dot <= 0 || dot == fileName.length - 1) return ""
        val rawExt = fileName.substring(dot + 1)
        if (rawExt.length > 16) return ""
        for (ch in rawExt) {
            val isAsciiAlphaNum = (ch in 'a'..'z') || (ch in 'A'..'Z') || (ch in '0'..'9')
            if (!isAsciiAlphaNum) return ""
        }
        return rawExt.lowercase(Locale.US)
    }

    internal fun opaqueStagingFileName(displayName: String?): String {
        val ext = sanitizeExtension(displayName).ifEmpty { "bin" }
        return "${UUID.randomUUID().toString().lowercase(Locale.US)}.$ext"
    }

    fun stageUri(
        context: Context,
        uri: Uri,
        stagingDir: File,
        assetId: String? = null,
    ): Map<String, Any?>? {
        if (!isSafeExternalContentUri(context, uri)) {
            throw SecurityException("Rejected unsafe content URI.")
        }
        stagingDir.mkdirs()
        val resolver = context.contentResolver
        val rawName = queryDisplayName(context, uri)
        val contentMime = resolver.getType(uri)
        val inferredMime = inferMimeType(rawName, contentMime)
        val fallbackExt = extensionForMime(inferredMime)
        val safeName = sanitizeFileName(
            rawName ?: "import_${UUID.randomUUID().toString().take(8)}$fallbackExt",
        )
        val finalMime = inferMimeType(safeName, contentMime)
        val kind = classifyKind(finalMime, safeName)

        val uniqueFileName = opaqueStagingFileName(safeName)
        val stagedFile = File(stagingDir, uniqueFileName)

        try {
            val stream = resolver.openInputStream(uri) ?: return null
            stream.use { input ->
                FileOutputStream(stagedFile).use { output ->
                    val buffer = ByteArray(STREAM_BUFFER_BYTES)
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
        } catch (e: Exception) {
            try {
                if (stagedFile.exists()) stagedFile.delete()
            } catch (_: Exception) {
            }
            throw e
        }

        return buildStagedFileMap(
            stagedFile = stagedFile,
            displayName = safeName,
            kind = kind,
            mimeType = finalMime,
            assetId = assetId,
        )
    }

    fun stageText(
        text: String,
        stagingDir: File,
        suggestedName: String? = null,
    ): Map<String, Any?> {
        stagingDir.mkdirs()
        val safeName = sanitizeFileName(
            suggestedName?.takeIf { it.isNotBlank() } ?: "shared_note.txt",
            fallbackPrefix = "shared_note",
        ).let { if (it.contains('.')) it else "$it.txt" }
        val stagedFile = File(stagingDir, opaqueStagingFileName(safeName))
        try {
            stagedFile.writeText(text, Charsets.UTF_8)
        } catch (e: Exception) {
            try {
                if (stagedFile.exists()) stagedFile.delete()
            } catch (_: Exception) {
            }
            throw e
        }
        return buildStagedFileMap(
            stagedFile = stagedFile,
            displayName = safeName,
            kind = "file",
            mimeType = "text/plain",
            assetId = null,
        )
    }

    private fun buildStagedFileMap(
        stagedFile: File,
        displayName: String,
        kind: String,
        mimeType: String,
        assetId: String?,
    ): Map<String, Any?> {
        var width: Int? = null
        var height: Int? = null
        var durationSeconds: Double? = null
        var thumbnailBytes: ByteArray? = null

        when (kind) {
            "photo" -> {
                val meta = extractPhotoMetadata(stagedFile)
                width = meta.width
                height = meta.height
                thumbnailBytes = meta.thumbnailBytes
            }
            "video" -> {
                val meta = extractVideoMetadata(stagedFile)
                width = meta.width
                height = meta.height
                durationSeconds = meta.durationSeconds
                thumbnailBytes = meta.thumbnailBytes
            }
            "audio" -> {
                val meta = extractAudioMetadata(stagedFile)
                durationSeconds = meta.durationSeconds
                thumbnailBytes = meta.thumbnailBytes
            }
        }

        val map = LinkedHashMap<String, Any?>()
        map["path"] = stagedFile.absolutePath
        map["name"] = displayName
        map["kind"] = kind
        map["mimeType"] = mimeType
        if (assetId != null) map["assetId"] = assetId
        if (width != null) map["width"] = width
        if (height != null) map["height"] = height
        if (durationSeconds != null) map["durationSeconds"] = durationSeconds
        if (thumbnailBytes != null) map["thumbnailBytes"] = thumbnailBytes
        map["deleteAfterImport"] = true
        return map
    }

    internal data class ExtractedMediaMeta(
        val width: Int? = null,
        val height: Int? = null,
        val durationSeconds: Double? = null,
        val thumbnailBytes: ByteArray? = null,
    )

    internal fun extractPhotoMetadata(file: File): ExtractedMediaMeta {
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            var rawW = bounds.outWidth
            var rawH = bounds.outHeight
            if (rawW <= 0 || rawH <= 0) return ExtractedMediaMeta()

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

            val sampleSize = computeInSampleSize(rawW, rawH, MAX_THUMBNAIL_DIMENSION)
            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val decoded = BitmapFactory.decodeFile(file.absolutePath, decodeOpts)
            val thumbBytes = decoded?.let { bmp ->
                try {
                    val oriented = applyExifOrientation(bmp, orientation)
                    try {
                        compressBoundedJpeg(oriented)
                    } finally {
                        if (oriented !== bmp) oriented.recycle()
                    }
                } finally {
                    bmp.recycle()
                }
            }
            ExtractedMediaMeta(width = finalW, height = finalH, thumbnailBytes = thumbBytes)
        } catch (_: Exception) {
            ExtractedMediaMeta()
        }
    }

    private fun extractVideoMetadata(file: File): ExtractedMediaMeta {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val rawW = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            val rawH = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            val rotation = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
            val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()

            val swap = rotation == 90 || rotation == 270
            val finalW = if (swap) rawH else rawW
            val finalH = if (swap) rawW else rawH
            val durationSec = durationMs?.takeIf { it > 0 }?.let { it / 1000.0 }

            val seekUs = if (durationMs != null && durationMs > 1000L) {
                (durationMs * 100L).coerceAtMost(2_000_000L)
            } else {
                0L
            }

            val frame: Bitmap? = try {
                retriever.getScaledFrameAtTime(
                    seekUs,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                    MAX_THUMBNAIL_DIMENSION,
                    MAX_THUMBNAIL_DIMENSION,
                )
            } catch (_: Exception) {
                retriever.getFrameAtTime(seekUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            }

            val thumbBytes = frame?.let { bmp ->
                try {
                    compressBoundedJpeg(bmp)
                } finally {
                    bmp.recycle()
                }
            }

            ExtractedMediaMeta(
                width = finalW?.takeIf { it > 0 },
                height = finalH?.takeIf { it > 0 },
                durationSeconds = durationSec,
                thumbnailBytes = thumbBytes,
            )
        } catch (_: Exception) {
            ExtractedMediaMeta()
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun extractAudioMetadata(file: File): ExtractedMediaMeta {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val durationMs = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()
            val durationSec = durationMs?.takeIf { it > 0 }?.let { it / 1000.0 }
            val artBytes = retriever.embeddedPicture?.let { rawArt ->
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(rawArt, 0, rawArt.size, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
                    null
                } else {
                    val decodeOpts = BitmapFactory.Options().apply {
                        inSampleSize = computeInSampleSize(
                            bounds.outWidth,
                            bounds.outHeight,
                            MAX_THUMBNAIL_DIMENSION,
                        )
                        inPreferredConfig = Bitmap.Config.ARGB_8888
                    }
                    val bmp = BitmapFactory.decodeByteArray(rawArt, 0, rawArt.size, decodeOpts)
                    bmp?.let {
                        try {
                            compressBoundedJpeg(it)
                        } finally {
                            it.recycle()
                        }
                    }
                }
            }
            ExtractedMediaMeta(durationSeconds = durationSec, thumbnailBytes = artBytes)
        } catch (_: Exception) {
            ExtractedMediaMeta()
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun compressBoundedJpeg(bitmap: Bitmap): ByteArray {
        val (targetW, targetH) = computeBoundedThumbnailSize(bitmap.width, bitmap.height)
        val scaled = if (targetW > 0 && targetH > 0 && (targetW != bitmap.width || targetH != bitmap.height)) {
            Bitmap.createScaledBitmap(bitmap, targetW, targetH, true)
        } else {
            bitmap
        }
        return try {
            ByteArrayOutputStream().use { out ->
                scaled.compress(Bitmap.CompressFormat.JPEG, THUMB_JPEG_QUALITY, out)
                out.toByteArray()
            }
        } finally {
            if (scaled !== bitmap) scaled.recycle()
        }
    }

    private fun applyExifOrientation(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            else -> return bitmap
        }
        return Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
    }

    private fun computeInSampleSize(width: Int, height: Int, targetMax: Int): Int {
        var sample = 1
        val longest = max(width, height)
        while ((longest / (sample * 2)) >= targetMax) {
            sample *= 2
        }
        return sample
    }

    private fun queryDisplayName(context: Context, uri: Uri): String? {
        try {
            context.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) {
                        val name = cursor.getString(idx)
                        if (!name.isNullOrBlank()) return name
                    }
                }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment
    }

    private fun fileExtension(fileName: String?): String {
        if (fileName.isNullOrBlank()) return ""
        val dot = fileName.lastIndexOf('.')
        if (dot < 0 || dot == fileName.length - 1) return ""
        return fileName.substring(dot + 1).lowercase()
    }

    private fun extensionForMime(mime: String): String {
        val match = MIME_BY_EXTENSION.entries.firstOrNull { it.value == mime }?.key
        return if (match != null) ".$match" else ""
    }
}
