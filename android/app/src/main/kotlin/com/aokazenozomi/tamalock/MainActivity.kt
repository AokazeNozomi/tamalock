package com.aokazenozomi.tamalock

import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.result.ActivityResult
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Primary Tamalock Android Activity.
 *
 * Extends [FlutterFragmentActivity] so AndroidX [androidx.biometric.BiometricPrompt]
 * and modern [ActivityResultLauncher] contracts work seamlessly on phones,
 * tablets, and foldables (Galaxy Z Fold / Pixel Fold).
 *
 * Enforces `FLAG_SECURE` by default on launch (matching `AppPreferences.blockScreenCapture`)
 * and observes `Sensor.TYPE_HINGE_ANGLE` to trigger `Lock on Fold` (`hingeFolded`)
 * whenever a foldable hinge transitions from open (`> 25°`) to closed (`<= 15°`).
 */
class MainActivity : FlutterFragmentActivity(), AndroidPlatformBridge.ActivityLaunchers, SensorEventListener {

    private lateinit var pickVisualMediaLauncher: ActivityResultLauncher<PickVisualMediaRequest>
    private lateinit var takePictureLauncher: ActivityResultLauncher<Uri>
    private lateinit var openDocumentLauncher: ActivityResultLauncher<Intent>
    private lateinit var openDocumentTreeLauncher: ActivityResultLauncher<Intent>
    private lateinit var intentSenderLauncher: ActivityResultLauncher<IntentSenderRequest>
    private lateinit var shareChooserLauncher: ActivityResultLauncher<Intent>

    private var pendingVisualMediaCallback: ((List<Uri>) -> Unit)? = null
    private var pendingTakePictureCallback: ((Boolean) -> Unit)? = null
    private var pendingOpenDocumentCallback: ((ActivityResult) -> Unit)? = null
    private var pendingOpenTreeCallback: ((ActivityResult) -> Unit)? = null
    private var pendingIntentSenderCallback: ((ActivityResult) -> Unit)? = null
    private var pendingShareChooserCallback: ((ActivityResult) -> Unit)? = null

    private var platformBridge: AndroidPlatformBridge? = null
    private var pendingUnlockBoxId: String? = null
    private var sensorManager: SensorManager? = null
    private var hingeAngleSensor: Sensor? = null
    private var wasHingeUnfolded = false

    override fun onCreate(savedInstanceState: Bundle?) {
        // Default screen-capture protection ON from frame 0 unless user disables it in Security Settings.
        val blockCapture = getSharedPreferences(AndroidPlatformBridge.PREFS_APP, Context.MODE_PRIVATE)
            .getBoolean(AndroidPlatformBridge.KEY_PREF_BLOCK_SCREEN_CAPTURE, true)
        if (blockCapture) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }

        super.onCreate(savedInstanceState)

        // Register ActivityResultLaunchers during CREATED (strictly before STARTED).
        pickVisualMediaLauncher = registerForActivityResult(
            ActivityResultContracts.PickMultipleVisualMedia(),
        ) { uris ->
            val cb = pendingVisualMediaCallback
            pendingVisualMediaCallback = null
            cb?.invoke(uris)
        }

        takePictureLauncher = registerForActivityResult(
            ActivityResultContracts.TakePicture(),
        ) { success ->
            val cb = pendingTakePictureCallback
            pendingTakePictureCallback = null
            cb?.invoke(success)
        }

        openDocumentLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult(),
        ) { result ->
            val cb = pendingOpenDocumentCallback
            pendingOpenDocumentCallback = null
            cb?.invoke(result)
        }

        openDocumentTreeLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult(),
        ) { result ->
            val cb = pendingOpenTreeCallback
            pendingOpenTreeCallback = null
            cb?.invoke(result)
        }

        intentSenderLauncher = registerForActivityResult(
            ActivityResultContracts.StartIntentSenderForResult(),
        ) { result ->
            val cb = pendingIntentSenderCallback
            pendingIntentSenderCallback = null
            cb?.invoke(result)
        }

        shareChooserLauncher = registerForActivityResult(
            ActivityResultContracts.StartActivityForResult(),
        ) { result ->
            val cb = pendingShareChooserCallback
            pendingShareChooserCallback = null
            cb?.invoke(result)
        }

        sensorManager = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            hingeAngleSensor = sensorManager?.getDefaultSensor(Sensor.TYPE_HINGE_ANGLE)
        }

        handleIncomingIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(incoming: Intent?) {
        val boxId = incoming?.getStringExtra(TamalockDocumentsProvider.EXTRA_UNLOCK_BOX_ID)
            ?.trim()
            ?.lowercase()
            ?.takeIf { it.isNotEmpty() }
            ?: return
        incoming.removeExtra(TamalockDocumentsProvider.EXTRA_UNLOCK_BOX_ID)
        val bridge = platformBridge
        if (bridge != null) {
            bridge.emitUnlockBoxRequested(boxId)
        } else {
            pendingUnlockBoxId = boxId
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        platformBridge?.detach()
        platformBridge = AndroidPlatformBridge(this, this).also { bridge ->
            bridge.attach(flutterEngine.dartExecutor.binaryMessenger)
            pendingUnlockBoxId?.let { boxId ->
                pendingUnlockBoxId = null
                bridge.emitUnlockBoxRequested(boxId)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        platformBridge?.detach()
        platformBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStart() {
        super.onStart()
        hingeAngleSensor?.let { sensor ->
            sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_NORMAL)
        }
    }

    override fun onStop() {
        sensorManager?.unregisterListener(this)
        wasHingeUnfolded = false
        super.onStop()
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (event == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        if (event.sensor.type != Sensor.TYPE_HINGE_ANGLE) return
        val angle = event.values.firstOrNull() ?: return
        if (angle > 25f) {
            wasHingeUnfolded = true
        } else if (wasHingeUnfolded && angle <= 15f) {
            wasHingeUnfolded = false
            platformBridge?.emitHingeFolded()
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        // No-op.
    }

    // -------------------------------------------------------------------------
    // ActivityLaunchers implementation (guarded against concurrent clobbering)
    // -------------------------------------------------------------------------

    override fun launchPickVisualMedia(
        request: PickVisualMediaRequest,
        callback: (List<Uri>) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingVisualMediaCallback != null) {
            onLaunchError("picker_busy", "Photo picker is already active.")
            return
        }
        pendingVisualMediaCallback = callback
        try {
            pickVisualMediaLauncher.launch(request)
        } catch (e: Exception) {
            pendingVisualMediaCallback = null
            onLaunchError("picker_unavailable", e.message ?: "Unable to launch photo picker.")
        }
    }

    override fun launchTakePicture(
        outputUri: Uri,
        callback: (Boolean) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingTakePictureCallback != null) {
            onLaunchError("picker_busy", "Camera capture is already active.")
            return
        }
        pendingTakePictureCallback = callback
        try {
            takePictureLauncher.launch(outputUri)
        } catch (e: Exception) {
            pendingTakePictureCallback = null
            onLaunchError("camera_unavailable", e.message ?: "Unable to launch camera.")
        }
    }

    override fun launchOpenDocument(
        intent: Intent,
        callback: (ActivityResult) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingOpenDocumentCallback != null) {
            onLaunchError("picker_busy", "Document picker is already active.")
            return
        }
        pendingOpenDocumentCallback = callback
        try {
            openDocumentLauncher.launch(intent)
        } catch (e: Exception) {
            pendingOpenDocumentCallback = null
            onLaunchError("picker_unavailable", e.message ?: "Unable to launch document picker.")
        }
    }

    override fun launchOpenDocumentTree(
        intent: Intent,
        callback: (ActivityResult) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingOpenTreeCallback != null) {
            onLaunchError("picker_busy", "Folder picker is already active.")
            return
        }
        pendingOpenTreeCallback = callback
        try {
            openDocumentTreeLauncher.launch(intent)
        } catch (e: Exception) {
            pendingOpenTreeCallback = null
            onLaunchError("picker_unavailable", e.message ?: "Unable to launch folder picker.")
        }
    }

    override fun launchIntentSender(
        request: IntentSenderRequest,
        callback: (ActivityResult) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingIntentSenderCallback != null) {
            onLaunchError("picker_busy", "System confirmation dialog is already active.")
            return
        }
        pendingIntentSenderCallback = callback
        try {
            intentSenderLauncher.launch(request)
        } catch (e: Exception) {
            pendingIntentSenderCallback = null
            onLaunchError("picker_unavailable", e.message ?: "Unable to launch system confirmation.")
        }
    }

    override fun launchShareChooser(
        intent: Intent,
        callback: (ActivityResult) -> Unit,
        onLaunchError: (code: String, message: String) -> Unit,
    ) {
        if (pendingShareChooserCallback != null) {
            onLaunchError("picker_busy", "Share sheet is already active.")
            return
        }
        pendingShareChooserCallback = callback
        try {
            shareChooserLauncher.launch(intent)
        } catch (e: Exception) {
            pendingShareChooserCallback = null
            onLaunchError("share_unavailable", e.message ?: "Unable to launch share sheet.")
        }
    }
}
