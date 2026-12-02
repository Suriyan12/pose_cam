package com.posecam.app.media

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Reference photo selection (`posecam/reference`): system photo picker → downsampled private
 * copy ([ReferenceImageStore]), plus the recent-references list. No storage permission needed:
 * the picker grants temporary read access to the chosen image only.
 */
class ReferencePlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    private lateinit var channel: MethodChannel
    private lateinit var store: ReferenceImageStore
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())
    private val pickContract = ActivityResultContracts.PickVisualMedia()
    private var activityBinding: ActivityPluginBinding? = null
    private var pendingPick: MethodChannel.Result? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        store = ReferenceImageStore(context.contentResolver, context.filesDir)
        channel = MethodChannel(binding.binaryMessenger, "posecam/reference").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result)
            "list" -> background(result) { store.list().map { it.toMap() } }
            "delete" -> {
                val path = call.argument<String>("path")
                    ?: return result.error(ReferenceImageStore.INVALID, "path is required", null)
                background(result) { store.delete(path) }
            }
            "touch" -> {
                val path = call.argument<String>("path")
                    ?: return result.error(ReferenceImageStore.INVALID, "path is required", null)
                background(result) { store.touch(path); null }
            }
            else -> result.notImplemented()
        }
    }

    private fun pick(result: MethodChannel.Result) {
        val activity = activityBinding?.activity
            ?: return result.error("invalidState", "No activity to show the photo picker", null)
        if (pendingPick != null) return result.error("invalidState", "The photo picker is already open", null)
        val intent = pickContract.createIntent(
            activity, PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly),
        )
        pendingPick = result
        try {
            activity.startActivityForResult(intent, PICK_REQUEST_CODE)
        } catch (e: ActivityNotFoundException) {
            pendingPick = null
            result.error("pickerUnavailable", "No photo picker is available on this device", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK_REQUEST_CODE) return false
        val result = pendingPick ?: return true
        pendingPick = null
        val uri = if (resultCode == Activity.RESULT_OK) pickContract.parseResult(resultCode, data) else null
        if (uri == null) {
            result.success(null) // cancelled
            return true
        }
        background(result) { store.import(uri).toMap() }
        return true
    }

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        scope.launch {
            val outcome = runCatching(block)
            main.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { e ->
                        Log.e(TAG, "Reference operation failed", e)
                        val code = (e as? ReferenceImageException)?.code ?: "unknown"
                        result.error(code, e.message ?: e.javaClass.simpleName, null)
                    },
                )
            }
        }
    }

    companion object {
        private const val TAG = "PoseCam/Reference"
        private const val PICK_REQUEST_CODE = 4102
    }
}
