package com.posecam.app.media

import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import android.util.Size
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream

/**
 * PoseCam's photos in MediaStore (`posecam/gallery`). Without any media permission an app sees
 * only the MediaStore rows it created, which is exactly the PoseCam album from this install.
 */
class GalleryPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler {

    private lateinit var channel: MethodChannel
    private lateinit var resolver: ContentResolver
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val main = Handler(Looper.getMainLooper())
    private var activityBinding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        resolver = binding.applicationContext.contentResolver
        channel = MethodChannel(binding.binaryMessenger, "posecam/gallery").also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
    }

    override fun onDetachedFromActivity() {
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "list" -> background(result) { list() }
            "thumbnail" -> {
                val uri = call.argument<String>("uri")?.let(Uri::parse) ?: return result.error("invalidArgument", "uri required", null)
                val size = call.argument<Number>("size")?.toInt()?.coerceIn(32, 1024) ?: 256
                background(result) { thumbnail(uri, size) }
            }
            "view" -> {
                val uri = call.argument<String>("uri")?.let(Uri::parse) ?: return result.error("invalidArgument", "uri required", null)
                view(uri, call.argument<String>("mimeType") ?: "image/*", result)
            }
            "openGalleryApp" -> openGalleryApp(result)
            "delete" -> {
                val uri = call.argument<String>("uri")?.let(Uri::parse) ?: return result.error("invalidArgument", "uri required", null)
                background(result) { resolver.delete(uri, null, null) > 0 }
            }
            else -> result.notImplemented()
        }
    }

    private fun list(): List<Map<String, Any?>> {
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val projection = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.MIME_TYPE,
            MediaStore.Images.Media.WIDTH,
            MediaStore.Images.Media.HEIGHT,
            MediaStore.Images.Media.SIZE,
            MediaStore.Images.Media.DATE_TAKEN,
        )
        val selection = "${MediaStore.Images.Media.RELATIVE_PATH} LIKE ? AND ${MediaStore.Images.Media.IS_PENDING} = 0"
        val args = arrayOf("${Environment.DIRECTORY_PICTURES}/${MediaSaver.ALBUM}/%")
        val items = mutableListOf<Map<String, Any?>>()
        resolver.query(collection, projection, selection, args, "${MediaStore.Images.Media.DATE_TAKEN} DESC")?.use { c ->
            val id = c.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val name = c.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val mime = c.getColumnIndexOrThrow(MediaStore.Images.Media.MIME_TYPE)
            val w = c.getColumnIndexOrThrow(MediaStore.Images.Media.WIDTH)
            val h = c.getColumnIndexOrThrow(MediaStore.Images.Media.HEIGHT)
            val size = c.getColumnIndexOrThrow(MediaStore.Images.Media.SIZE)
            val taken = c.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_TAKEN)
            while (c.moveToNext()) {
                items += mapOf(
                    "uri" to ContentUris.withAppendedId(collection, c.getLong(id)).toString(),
                    "displayName" to c.getString(name),
                    "mimeType" to c.getString(mime),
                    "width" to c.getInt(w),
                    "height" to c.getInt(h),
                    "sizeBytes" to c.getLong(size),
                    "dateTakenMs" to c.getLong(taken),
                )
            }
        }
        return items
    }

    private fun thumbnail(uri: Uri, size: Int): ByteArray {
        val bitmap = resolver.loadThumbnail(uri, Size(size, size), null)
        return ByteArrayOutputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 85, out)
            bitmap.recycle()
            out.toByteArray()
        }
    }

    private fun view(uri: Uri, mimeType: String, result: MethodChannel.Result) {
        val activity = activityBinding?.activity ?: return result.error("invalidState", "No activity", null)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, mimeType)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            activity.startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("noViewer", "No app can open this photo", null)
        }
    }

    /** Opens the device's default gallery app, which can show every photo in Pictures/PoseCam. */
    private fun openGalleryApp(result: MethodChannel.Result) {
        val activity = activityBinding?.activity ?: return result.error("invalidState", "No activity", null)
        val intent = Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_GALLERY)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            activity.startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("noViewer", "No gallery app is installed", null)
        }
    }

    private fun background(result: MethodChannel.Result, block: () -> Any?) {
        scope.launch {
            val outcome = runCatching(block)
            main.post {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { e ->
                        Log.w(TAG, "Gallery operation failed", e)
                        val code = if (e is SecurityException) "notOwned" else "unknown"
                        result.error(code, e.message ?: e.javaClass.simpleName, null)
                    },
                )
            }
        }
    }

    companion object {
        private const val TAG = "PoseCam/Gallery"
    }
}
