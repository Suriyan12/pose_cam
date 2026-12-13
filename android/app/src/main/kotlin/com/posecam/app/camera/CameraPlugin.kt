package com.posecam.app.camera

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.posecam.app.media.MediaSaver
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Flutter ⇄ native bridge for the camera engine.
 * MethodChannel `posecam/camera` for commands, EventChannel `posecam/camera/events` for state.
 */
class CameraPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener {

    private lateinit var methods: MethodChannel
    private lateinit var events: EventChannel
    private var eventSink: EventChannel.EventSink? = null
    private var engine: CameraEngine? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPermission: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        engine = CameraEngine(context, binding.textureRegistry, MediaSaver(context.contentResolver, context.getExternalFilesDir(null))) { event ->
            eventSink?.success(event)
        }
        methods = MethodChannel(binding.binaryMessenger, "posecam/camera").also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, "posecam/camera/events").also {
            it.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                    eventSink = sink
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        engine?.dispose()
        engine = null
    }

    // ------------------------------------------------------------------ activity

    private val lifecycleCallbacks = object : Application.ActivityLifecycleCallbacks {
        override fun onActivityResumed(activity: Activity) {
            if (activity === activityBinding?.activity) engine?.onActivityResumed()
        }

        override fun onActivityPaused(activity: Activity) {
            if (activity === activityBinding?.activity) engine?.onActivityPaused()
        }

        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
        override fun onActivityStarted(activity: Activity) = Unit
        override fun onActivityStopped(activity: Activity) = Unit
        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
        override fun onActivityDestroyed(activity: Activity) = Unit
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
        binding.activity.application.registerActivityLifecycleCallbacks(lifecycleCallbacks)
    }

    override fun onDetachedFromActivity() {
        setKeepScreenOn(false)
        activityBinding?.let {
            it.removeRequestPermissionsResultListener(this)
            it.activity.application.unregisterActivityLifecycleCallbacks(lifecycleCallbacks)
        }
        activityBinding = null
        pendingPermission?.success(PERMISSION_DENIED)
        pendingPermission = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    // ------------------------------------------------------------------ methods

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val engine = engine ?: return result.error(CameraErrorCode.INVALID_STATE.wire, "Camera engine not attached", null)
        try {
            when (call.method) {
                "getCameras" -> result.success(engine.cameraIds().map { engine.capabilities(it).toMap() })
                "checkPermission" -> result.success(if (hasPermission()) PERMISSION_GRANTED else PERMISSION_DENIED)
                "requestPermission" -> requestPermission(result)
                "openAppSettings" -> openAppSettings(result)
                "open" -> {
                    val cameraId = call.argument<String>("cameraId")
                        ?: return result.error(CameraErrorCode.INVALID_ARGUMENT.wire, "cameraId is required", null)
                    val aspect = CaptureAspect.fromWire(call.argument<String>("aspect"))
                    val w = call.argument<Number>("stillWidth")?.toInt()
                    val h = call.argument<Number>("stillHeight")?.toInt()
                    val still = if (w != null && h != null) Dim(w, h) else null
                    val raw = call.argument<Boolean>("raw") == true
                    val pose = call.argument<Boolean>("poseAnalysis") == true
                    engine.open(CameraEngine.OpenConfig(cameraId, aspect, still, raw, pose)) {
                        if (it.isSuccess) setKeepScreenOn(true)
                        it.reply(result)
                    }
                }
                "updateSettings" -> {
                    @Suppress("UNCHECKED_CAST")
                    val update = call.arguments as? Map<String, Any?>
                        ?: return result.error(CameraErrorCode.INVALID_ARGUMENT.wire, "settings map required", null)
                    engine.updateSettings(update) { it.reply(result) }
                }
                "focusAt" -> {
                    val x = call.argument<Number>("x")?.toFloat()
                    val y = call.argument<Number>("y")?.toFloat()
                    if (x == null || y == null || x !in 0f..1f || y !in 0f..1f) {
                        return result.error(CameraErrorCode.INVALID_ARGUMENT.wire, "x and y must be within 0..1", null)
                    }
                    engine.focusAt(x, y) { it.reply(result) }
                }
                "resetFocus" -> engine.resetFocus { it.reply(result) }
                "close" -> {
                    setKeepScreenOn(false)
                    engine.close(call.argument<Boolean>("keepSettings") == true) { it.reply(result) { null } }
                }
                "capture" -> engine.capture { it.reply(result) }
                "setPoseDetection" -> {
                    engine.setPoseDetection(call.argument<Boolean>("enabled") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: CameraException) {
            result.error(e.code.wire, e.message, null)
        } catch (e: Exception) {
            Log.e(TAG, "Unhandled error in ${call.method}", e)
            result.error(CameraErrorCode.UNKNOWN.wire, e.message ?: e.javaClass.simpleName, null)
        }
    }

    private fun <T> Result<T>.reply(result: MethodChannel.Result, transform: (T) -> Any? = { it }) {
        fold(
            onSuccess = { result.success(transform(it)) },
            onFailure = {
                val ce = it.asCameraException(CameraErrorCode.UNKNOWN)
                result.error(ce.code.wire, ce.message, null)
            },
        )
    }

    /** The screen stays on while the camera is open (composing a pose takes time); never otherwise. */
    private fun setKeepScreenOn(on: Boolean) {
        val window = activityBinding?.activity?.window ?: return
        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun hasPermission(): Boolean {
        val context = activityBinding?.activity ?: return false
        return ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val activity = activityBinding?.activity
            ?: return result.error(CameraErrorCode.INVALID_STATE.wire, "No activity to request permission from", null)
        if (hasPermission()) return result.success(PERMISSION_GRANTED)
        if (pendingPermission != null) {
            return result.error(CameraErrorCode.INVALID_STATE.wire, "A permission request is already in progress", null)
        }
        pendingPermission = result
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), PERMISSION_REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray): Boolean {
        if (requestCode != PERMISSION_REQUEST_CODE) return false
        val result = pendingPermission ?: return true
        pendingPermission = null
        val activity = activityBinding?.activity
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        val status = when {
            granted -> PERMISSION_GRANTED
            // After a denial, "no rationale" means the system will not show the dialog again.
            activity != null && !ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.CAMERA) ->
                PERMISSION_PERMANENTLY_DENIED
            else -> PERMISSION_DENIED
        }
        result.success(status)
        return true
    }

    private fun openAppSettings(result: MethodChannel.Result) {
        val activity = activityBinding?.activity
            ?: return result.error(CameraErrorCode.INVALID_STATE.wire, "No activity", null)
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
        activity.startActivity(intent)
        result.success(null)
    }

    companion object {
        private const val TAG = "PoseCam/CameraPlugin"
        private const val PERMISSION_REQUEST_CODE = 4101
        private const val PERMISSION_GRANTED = "granted"
        private const val PERMISSION_DENIED = "denied"
        private const val PERMISSION_PERMANENTLY_DENIED = "permanentlyDenied"
    }
}
