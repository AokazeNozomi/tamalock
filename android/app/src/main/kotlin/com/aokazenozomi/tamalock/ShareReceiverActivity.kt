package com.aokazenozomi.tamalock

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import androidx.core.content.IntentCompat
import com.aokazenozomi.tamalock.media.MediaMetadataHelper
import java.io.File
import java.util.Collections
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Transparent Android OS Share Target (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`)
 * that streams incoming content URIs into private `noBackupFilesDir/import_staging/`
 * with bounded thumbnails & EXIF metadata, then forwards the staged batch to
 * [MainActivity] over `com.aokazenozomi.tamalock/share_target`.
 *
 * Pending batches are retained in-memory across cold starts so
 * `takePendingSharedFiles` never loses an incoming share.
 */
class ShareReceiverActivity : Activity() {

    companion object {
        const val EXTRA_FROM_SHARE_TARGET = "com.aokazenozomi.tamalock.EXTRA_FROM_SHARE_TARGET"

        private val queueLock = Any()
        private val pendingSharedFiles = ArrayList<Map<String, Any?>>()

        @Volatile
        private var liveDeliveryCallback: ((List<Map<String, Any?>>) -> Unit)? = null

        private val stagingExecutor = Executors.newSingleThreadExecutor { r ->
            Thread(r, "tamalock-share-staging").apply { isDaemon = true }
        }

        internal val activeStagingDirs: MutableSet<String> =
            Collections.synchronizedSet(HashSet<String>())

        internal fun protectedStagingDirPaths(): Set<String> {
            val protected = HashSet<String>()
            synchronized(activeStagingDirs) {
                protected.addAll(activeStagingDirs)
            }
            synchronized(queueLock) {
                for (entry in pendingSharedFiles) {
                    val path = entry["path"] as? String ?: continue
                    File(path).parentFile?.let { parent ->
                        val canonical = try {
                            parent.canonicalPath
                        } catch (_: Exception) {
                            parent.absolutePath
                        }
                        protected.add(canonical)
                    }
                }
            }
            return protected
        }

        fun registerLiveDelivery(callback: ((List<Map<String, Any?>>) -> Unit)?) {
            val toDeliver: List<Map<String, Any?>>?
            synchronized(queueLock) {
                liveDeliveryCallback = callback
                toDeliver = if (callback != null && pendingSharedFiles.isNotEmpty()) {
                    val copy = ArrayList(pendingSharedFiles)
                    pendingSharedFiles.clear()
                    copy
                } else {
                    null
                }
            }
            if (callback != null && !toDeliver.isNullOrEmpty()) {
                callback.invoke(toDeliver)
            }
        }

        /**
         * Atomically drains any pending cold-start shared files AND registers
         * [callback] for subsequent warm shares under [queueLock], ensuring no
         * warm share arriving right at registration time can be lost or duplicated.
         */
        fun drainPendingAndRegisterLiveDelivery(
            callback: (List<Map<String, Any?>>) -> Unit,
        ): List<Map<String, Any?>> = synchronized(queueLock) {
            liveDeliveryCallback = callback
            if (pendingSharedFiles.isEmpty()) {
                emptyList()
            } else {
                val copy = ArrayList(pendingSharedFiles)
                pendingSharedFiles.clear()
                copy
            }
        }

        // Retained as internal test hook for AndroidBridgeUnitTest.kt.
        internal fun drainPendingSharedFiles(): List<Map<String, Any?>> = synchronized(queueLock) {
            if (pendingSharedFiles.isEmpty()) return emptyList()
            val copy = ArrayList(pendingSharedFiles)
            pendingSharedFiles.clear()
            copy
        }

        internal fun enqueueOrDeliver(files: List<Map<String, Any?>>) {
            if (files.isEmpty()) return
            val callback: ((List<Map<String, Any?>>) -> Unit)?
            synchronized(queueLock) {
                callback = liveDeliveryCallback
                if (callback == null) {
                    pendingSharedFiles.addAll(files)
                }
            }
            callback?.invoke(files)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val blockCapture = getSharedPreferences(AndroidPlatformBridge.PREFS_APP, Context.MODE_PRIVATE)
            .getBoolean(AndroidPlatformBridge.KEY_PREF_BLOCK_SCREEN_CAPTURE, true)
        if (blockCapture) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        super.onCreate(savedInstanceState)
        handleShareIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShareIntent(intent)
    }

    private fun handleShareIntent(shareIntent: Intent?) {
        if (shareIntent == null) {
            finish()
            return
        }

        val action = shareIntent.action
        val rawUris = ArrayList<Uri>()
        when (action) {
            Intent.ACTION_SEND -> {
                IntentCompat.getParcelableExtra(shareIntent, Intent.EXTRA_STREAM, Uri::class.java)
                    ?.let { rawUris.add(it) }
            }
            Intent.ACTION_SEND_MULTIPLE -> {
                IntentCompat.getParcelableArrayListExtra(
                    shareIntent,
                    Intent.EXTRA_STREAM,
                    Uri::class.java,
                )?.let { rawUris.addAll(it) }
            }
        }

        val appContext = applicationContext
        val uris = rawUris.filter { MediaMetadataHelper.isSafeExternalContentUri(appContext, it) }

        val sharedText = if (rawUris.isEmpty() && action == Intent.ACTION_SEND) {
            shareIntent.getStringExtra(Intent.EXTRA_TEXT)?.takeIf { it.isNotBlank() }
        } else {
            null
        }
        val sharedSubject = shareIntent.getStringExtra(Intent.EXTRA_SUBJECT)

        if (uris.isEmpty() && sharedText == null) {
            finish()
            return
        }

        val stagingDir = File(File(appContext.noBackupFilesDir, "import_staging"), UUID.randomUUID().toString())
        val stagingCanonical = try {
            stagingDir.canonicalPath
        } catch (_: Exception) {
            stagingDir.absolutePath
        }
        activeStagingDirs.add(stagingCanonical)

        stagingExecutor.execute {
            try {
                val staged = ArrayList<Map<String, Any?>>()
                for (uri in uris) {
                    try {
                        MediaMetadataHelper.stageUri(appContext, uri, stagingDir)?.let { staged.add(it.toChannelMap()) }
                    } catch (_: Exception) {
                        // Skip unreadable or rejected stream entries without aborting the batch.
                    }
                }
                if (staged.isEmpty() && sharedText != null) {
                    try {
                        staged.add(MediaMetadataHelper.stageText(sharedText, stagingDir, sharedSubject).toChannelMap())
                    } catch (_: Exception) {
                    }
                }

                if (staged.isNotEmpty()) {
                    enqueueOrDeliver(staged)
                    val launchMain = Intent(appContext, MainActivity::class.java).apply {
                        addFlags(
                            Intent.FLAG_ACTIVITY_NEW_TASK or
                                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                                Intent.FLAG_ACTIVITY_CLEAR_TOP,
                        )
                        putExtra(EXTRA_FROM_SHARE_TARGET, true)
                    }
                    appContext.startActivity(launchMain)
                } else {
                    try {
                        stagingDir.deleteRecursively()
                    } catch (_: Exception) {
                    }
                }
            } finally {
                activeStagingDirs.remove(stagingCanonical)
                runOnUiThread { finish() }
            }
        }
    }
}
