package com.aokazenozomi.tamalock.dragdrop

import android.content.ClipData
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Point
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.DragEvent
import android.view.View
import androidx.fragment.app.FragmentActivity
import com.aokazenozomi.tamalock.ShareReceiverActivity
import com.aokazenozomi.tamalock.TamalockDragTokenRegistry
import com.aokazenozomi.tamalock.crypto.AndroidSessionKeyHolder
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Arrays
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Coordinates bidirectional Android drag-and-drop for [AndroidPlatformBridge],
 * including zero-disk-plaintext outgoing streams backed by [TamalockDragTokenRegistry].
 */
internal class AndroidDragDropController(
    private val activity: FragmentActivity,
    private val mainHandler: Handler,
    private val executeIo: (onRejected: (() -> Unit)?, task: () -> Unit) -> Unit,
    private val deleteRecursivelyNoFollow: (File) -> Unit,
) {
    private companion object {
        const val MAX_DROPPED_FILES = 512
        const val OUTGOING_DRAG_GRACE_MS = 45_000L
    }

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

    fun attach(channel: MethodChannel) {
        desktopDropChannel = channel
        val host = activity.findViewById<View>(android.R.id.content) ?: activity.window?.decorView
        dragHostView = host
        host?.setOnDragListener { _, event -> handleDragEvent(event) }
    }

    fun detach() {
        revokeAll()
        dragHostView?.setOnDragListener(null)
        dragHostView = null
        desktopDropChannel = null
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

        executeIo({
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
                        )?.let { staged.add(it.toChannelMap()) }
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

    fun handleStartExternalDrag(call: MethodCall, result: MethodChannel.Result) {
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

    fun revokeForBox(boxId: String) {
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

    fun revokeAll() {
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
}
