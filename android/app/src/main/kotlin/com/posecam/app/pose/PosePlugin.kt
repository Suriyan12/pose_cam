package com.posecam.app.pose

import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.pose.PoseDetection
import com.google.mlkit.vision.pose.defaults.PoseDetectorOptions
import com.posecam.app.camera.Dim
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.File

/**
 * `posecam/pose`: detects the pose in a reference image (on-device, offline). The reference
 * copy is already upright (EXIF applied on import), so landmarks are normalized to the image
 * as displayed.
 */
class PosePlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var channel: MethodChannel
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())
    private val detector by lazy {
        PoseDetection.getClient(PoseDetectorOptions.Builder().setDetectorMode(PoseDetectorOptions.SINGLE_IMAGE_MODE).build())
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "posecam/pose").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "detectImage" -> {
                val path = call.argument<String>("path")
                    ?: return result.error("invalidArgument", "path is required", null)
                scope.launch {
                    val reply = runCatching { detect(path) }
                    main.post {
                        reply.fold(
                            { result.success(it) },
                            { e ->
                                Log.w(TAG, "Reference pose detection failed", e)
                                result.error("poseFailed", e.message ?: "Pose detection failed", null)
                            },
                        )
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun detect(path: String): Map<String, Any?> {
        val file = File(path)
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "Not a readable image" }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_EDGE) sample *= 2
        val bitmap = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: error("Not a readable image")
        try {
            val pose = Tasks.await(detector.process(InputImage.fromBitmap(bitmap, 0)))
            val points = pose.allPoseLandmarks
            val landmarks = if (points.size < PoseMath.LANDMARKS) null
            else PoseMath.pack(
                points.map { Triple(it.position.x, it.position.y, it.inFrameLikelihood) },
                Dim(bitmap.width, bitmap.height),
            )
            Log.i(TAG, "Reference pose: ${if (landmarks == null) "none" else "found"} (${bitmap.width}x${bitmap.height})")
            return mapOf("landmarks" to landmarks, "width" to bitmap.width, "height" to bitmap.height)
        } finally {
            bitmap.recycle()
        }
    }

    companion object {
        private const val TAG = "PoseCam/Pose"
        private const val MAX_EDGE = 1280
    }
}
