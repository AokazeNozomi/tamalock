package com.aokazenozomi.tamalock

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.IBinder
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.KeyEvent
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle
import androidx.media.session.MediaButtonReceiver

/**
 * Foreground Android [MediaSessionCompat] service for Tamalock encrypted audio
 * playback. Respects whatever redacted/unredacted title, artist, and artwork
 * Flutter supplies, and forwards lock-screen / Bluetooth / notification
 * transport commands back to Dart via [remoteCommandListener].
 */
class MediaPlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "tamalock_media_playback"
        private const val NOTIFICATION_ID = 10042

        private const val ACTION_UPDATE = "com.aokazenozomi.tamalock.media.UPDATE"
        private const val ACTION_CLEAR = "com.aokazenozomi.tamalock.media.CLEAR"
        private const val ACTION_TOGGLE = "com.aokazenozomi.tamalock.media.TOGGLE"
        private const val ACTION_SKIP_BACK = "com.aokazenozomi.tamalock.media.SKIP_BACK"
        private const val ACTION_SKIP_FORWARD = "com.aokazenozomi.tamalock.media.SKIP_FORWARD"

        private const val EXTRA_TITLE = "title"
        private const val EXTRA_ARTIST = "artist"
        private const val EXTRA_DURATION_SEC = "durationSeconds"
        private const val EXTRA_POSITION_SEC = "positionSeconds"
        private const val EXTRA_IS_PLAYING = "isPlaying"
        private const val EXTRA_PLAYBACK_RATE = "playbackRate"
        private const val EXTRA_STARTED_FOREGROUND = "startedAsForeground"

        private const val MAX_ARTWORK_DIM = 256
        private const val MAX_ARTWORK_BYTES = 4 * 1024 * 1024

        private val artworkLock = Any()
        private var cachedArtworkBytes: ByteArray? = null

        @Volatile
        var remoteCommandListener: ((command: String, args: Map<String, Any>) -> Unit)? = null

        internal fun clearCachedArtworkBytes() {
            synchronized(artworkLock) {
                cachedArtworkBytes?.fill(0)
                cachedArtworkBytes = null
            }
        }

        private fun replaceCachedArtworkBytes(artworkBytes: ByteArray?) {
            val next = artworkBytes
                ?.takeIf { it.isNotEmpty() && it.size <= MAX_ARTWORK_BYTES }
                ?.copyOf()
            synchronized(artworkLock) {
                cachedArtworkBytes?.fill(0)
                cachedArtworkBytes = next
            }
        }

        private fun copyCachedArtworkBytes(): ByteArray? = synchronized(artworkLock) {
            cachedArtworkBytes?.copyOf()
        }

        fun updateNowPlaying(
            context: Context,
            title: String,
            artist: String?,
            durationSeconds: Double,
            positionSeconds: Double,
            isPlaying: Boolean,
            playbackRate: Double,
            artworkBytes: ByteArray?,
        ) {
            replaceCachedArtworkBytes(artworkBytes)

            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_ARTIST, artist)
                putExtra(EXTRA_DURATION_SEC, durationSeconds)
                putExtra(EXTRA_POSITION_SEC, positionSeconds)
                putExtra(EXTRA_IS_PLAYING, isPlaying)
                putExtra(EXTRA_PLAYBACK_RATE, playbackRate)
                putExtra(EXTRA_STARTED_FOREGROUND, isPlaying)
            }
            try {
                if (isPlaying) {
                    ContextCompat.startForegroundService(context, intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {
                // Non-fatal if OS disallows background service start during transition.
            }
        }

        fun clearNowPlaying(context: Context) {
            clearCachedArtworkBytes()
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(NOTIFICATION_ID)
            } catch (_: Exception) {
            }
            try {
                val intent = Intent(context, MediaPlaybackService::class.java).apply {
                    action = ACTION_CLEAR
                }
                context.stopService(intent)
            } catch (_: Exception) {
            }
        }

        internal fun decodeBoundedBitmap(bytes: ByteArray, maxDim: Int = MAX_ARTWORK_DIM): Bitmap? {
            if (bytes.isEmpty()) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            val rawW = bounds.outWidth
            val rawH = bounds.outHeight
            if (rawW <= 0 || rawH <= 0) return null
            var sample = 1
            val longest = maxOf(rawW, rawH)
            while ((longest / (sample * 2)) >= maxDim) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
        }
    }

    private var mediaSession: MediaSessionCompat? = null
    private var currentArtwork: Bitmap? = null
    private var isInForeground = false

    override fun onCreate() {
        super.onCreate()
        ensureNotificationChannel()
        mediaSession = MediaSessionCompat(this, "TamalockMediaSession").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    dispatchRemoteCommand("play")
                }

                override fun onPause() {
                    dispatchRemoteCommand("pause")
                }

                override fun onSkipToPrevious() {
                    dispatchRemoteCommand("skipBackward")
                }

                override fun onRewind() {
                    dispatchRemoteCommand("skipBackward")
                }

                override fun onSkipToNext() {
                    dispatchRemoteCommand("skipForward")
                }

                override fun onFastForward() {
                    dispatchRemoteCommand("skipForward")
                }

                override fun onSeekTo(pos: Long) {
                    dispatchRemoteCommand(
                        "seek",
                        mapOf("positionSeconds" to (pos.coerceAtLeast(0L) / 1000.0)),
                    )
                }

                override fun onStop() {
                    dispatchRemoteCommand("pause")
                    stopPlaybackForeground()
                }

                override fun onMediaButtonEvent(mediaButtonEvent: Intent?): Boolean {
                    val keyEvent: KeyEvent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        mediaButtonEvent?.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        mediaButtonEvent?.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
                    }
                    if (keyEvent != null &&
                        keyEvent.action == KeyEvent.ACTION_DOWN &&
                        keyEvent.keyCode == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
                    ) {
                        dispatchRemoteCommand("toggle")
                        return true
                    }
                    return super.onMediaButtonEvent(mediaButtonEvent)
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null) {
            // Satisfy Android's foreground service contract on unexpected null restarts before stopping.
            startForegroundSafe(buildFallbackNotification())
            stopPlaybackForeground()
            return START_NOT_STICKY
        }

        val startedAsForeground = intent.getBooleanExtra(EXTRA_STARTED_FOREGROUND, false)
        MediaButtonReceiver.handleIntent(mediaSession, intent)

        when (intent.action) {
            ACTION_CLEAR -> {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(buildFallbackNotification())
                }
                stopPlaybackForeground()
                return START_NOT_STICKY
            }
            ACTION_TOGGLE -> {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(buildFallbackNotification())
                }
                dispatchRemoteCommand("toggle")
                return START_NOT_STICKY
            }
            ACTION_SKIP_BACK -> {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(buildFallbackNotification())
                }
                dispatchRemoteCommand("skipBackward")
                return START_NOT_STICKY
            }
            ACTION_SKIP_FORWARD -> {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(buildFallbackNotification())
                }
                dispatchRemoteCommand("skipForward")
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "Tamalock Audio"
                val artist = intent.getStringExtra(EXTRA_ARTIST) ?: "Encrypted Vault"
                val durationSec = intent.getDoubleExtra(EXTRA_DURATION_SEC, 0.0)
                val positionSec = intent.getDoubleExtra(EXTRA_POSITION_SEC, 0.0)
                val isPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, false)
                val rate = intent.getDoubleExtra(EXTRA_PLAYBACK_RATE, 1.0).toFloat()
                val artBytes = copyCachedArtworkBytes()

                try {
                    updateSessionAndNotification(
                        title = title,
                        artist = artist,
                        durationMs = (durationSec * 1000.0).toLong().coerceAtLeast(0L),
                        positionMs = (positionSec * 1000.0).toLong().coerceAtLeast(0L),
                        isPlaying = isPlaying,
                        playbackRate = if (isPlaying) rate else 0f,
                        artworkBytes = artBytes,
                        startedAsForeground = startedAsForeground,
                    )
                } finally {
                    artBytes?.fill(0)
                }
            }
            else -> {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(buildFallbackNotification())
                    stopPlaybackForeground()
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        currentArtwork = null
        clearCachedArtworkBytes()
        isInForeground = false
        mediaSession?.setMetadata(null)
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun dispatchRemoteCommand(command: String, extras: Map<String, Any> = emptyMap()) {
        val payload = LinkedHashMap<String, Any>()
        payload["command"] = command
        payload.putAll(extras)
        remoteCommandListener?.invoke(command, payload)
    }

    private fun updateSessionAndNotification(
        title: String,
        artist: String,
        durationMs: Long,
        positionMs: Long,
        isPlaying: Boolean,
        playbackRate: Float,
        artworkBytes: ByteArray?,
        startedAsForeground: Boolean,
    ) {
        val session = mediaSession ?: return

        // Never call Bitmap.recycle() on bitmaps shared with NotificationManager / MediaSession.
        currentArtwork = artworkBytes?.let { bytes ->
            try {
                decodeBoundedBitmap(bytes, MAX_ARTWORK_DIM)
            } catch (_: Exception) {
                null
            }
        }

        val metadataBuilder = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
        currentArtwork?.let { bmp ->
            metadataBuilder.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, bmp)
        }
        session.setMetadata(metadataBuilder.build())

        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_REWIND or
            PlaybackStateCompat.ACTION_FAST_FORWARD or
            PlaybackStateCompat.ACTION_SEEK_TO or
            PlaybackStateCompat.ACTION_STOP

        val stateCode = if (isPlaying) {
            PlaybackStateCompat.STATE_PLAYING
        } else {
            PlaybackStateCompat.STATE_PAUSED
        }

        session.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setState(stateCode, positionMs, playbackRate)
                .build(),
        )
        session.isActive = true

        val notification = buildNotification(session, title, artist, isPlaying)
        try {
            if (isPlaying) {
                startForegroundSafe(notification)
            } else {
                if (startedAsForeground && !isInForeground) {
                    startForegroundSafe(notification)
                }
                if (isInForeground) {
                    ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH)
                    isInForeground = false
                }
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            // Avoid crashing if foreground start is temporarily restricted.
        }
    }

    private fun startForegroundSafe(notification: Notification) {
        try {
            val serviceType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            } else {
                0
            }
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, serviceType)
            isInForeground = true
        } catch (_: Exception) {
        }
    }

    private fun buildFallbackNotification(): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Tamalock Audio")
            .setContentText("Encrypted Vault")
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun buildNotification(
        session: MediaSessionCompat,
        title: String,
        artist: String,
        isPlaying: Boolean,
    ): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val skipBackIntent = serviceActionPendingIntent(ACTION_SKIP_BACK, 1)
        val toggleIntent = serviceActionPendingIntent(ACTION_TOGGLE, 2)
        val skipFwdIntent = serviceActionPendingIntent(ACTION_SKIP_FORWARD, 3)

        val playPauseIcon = if (isPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val playPauseLabel = if (isPlaying) "Pause" else "Play"

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(artist)
            .setContentIntent(contentPendingIntent)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(android.R.drawable.ic_media_rew, "Back", skipBackIntent)
            .addAction(playPauseIcon, playPauseLabel, toggleIntent)
            .addAction(android.R.drawable.ic_media_ff, "Forward", skipFwdIntent)
            .setStyle(
                MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2),
            )

        currentArtwork?.let { builder.setLargeIcon(it) }
        return builder.build()
    }

    private fun serviceActionPendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun stopPlaybackForeground() {
        currentArtwork = null
        clearCachedArtworkBytes()
        mediaSession?.setMetadata(null)
        mediaSession?.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setState(PlaybackStateCompat.STATE_NONE, 0L, 0f)
                .build(),
        )
        mediaSession?.isActive = false
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        isInForeground = false
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        stopSelf()
    }

    private fun ensureNotificationChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Audio Playback",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Controls for encrypted Tamalock audio playback"
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        nm.createNotificationChannel(channel)
    }
}
