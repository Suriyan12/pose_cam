package com.posecam.app.media

import android.content.ContentResolver
import android.content.ContentValues
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import com.posecam.app.camera.CameraErrorCode
import com.posecam.app.camera.CameraException
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Saves captures into the shared Pictures/PoseCam album through MediaStore (scoped storage,
 * API 29+, no storage permission). Bytes are written exactly as produced by the camera HAL.
 */
class MediaSaver(private val resolver: ContentResolver) {

    data class Saved(val uri: Uri, val displayName: String, val sizeBytes: Long)

    private val nameLock = Any()
    private var lastBaseName: String? = null
    private var sameSecondCounter = 0

    /** Unique `PoseCam_yyyyMMdd_HHmmss[_n]` base name; `_n` only for several captures in one second. */
    fun nextBaseName(now: Date = Date()): String = synchronized(nameLock) {
        val base = "PoseCam_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(now)
        if (base == lastBaseName) {
            sameSecondCounter++
            "${base}_$sameSecondCounter"
        } else {
            lastBaseName = base
            sameSecondCounter = 0
            base
        }
    }

    /**
     * Writes [bytes] as a new image. The row is inserted with IS_PENDING=1 so other apps never
     * see a half-written file; on any failure the row is deleted.
     */
    fun saveImage(bytes: ByteArray, baseName: String, mimeType: String, extension: String, dateTakenMs: Long): Saved {
        val displayName = "$baseName.$extension"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Images.Media.MIME_TYPE, mimeType)
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$ALBUM")
            put(MediaStore.Images.Media.DATE_TAKEN, dateTakenMs)
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = try {
            resolver.insert(collection, values)
        } catch (e: Exception) {
            throw CameraException(CameraErrorCode.SAVE_FAILED, "Could not create gallery entry", e)
        } ?: throw CameraException(CameraErrorCode.SAVE_FAILED, "Could not create gallery entry")

        try {
            val stream = resolver.openOutputStream(uri, "w")
                ?: throw IOException("No output stream for $uri")
            val t0 = android.os.SystemClock.elapsedRealtime()
            stream.use { it.write(bytes) }
            val t1 = android.os.SystemClock.elapsedRealtime()
            val publish = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            resolver.update(uri, publish, null, null)
            Log.d(TAG, "write ${t1 - t0} ms, publish ${android.os.SystemClock.elapsedRealtime() - t1} ms")
            return Saved(uri, displayName, bytes.size.toLong())
        } catch (e: Exception) {
            try {
                resolver.delete(uri, null, null)
            } catch (cleanup: Exception) {
                Log.w(TAG, "Failed to delete pending row after save error", cleanup)
            }
            if (isOutOfSpace(e)) {
                throw CameraException(CameraErrorCode.INSUFFICIENT_STORAGE, "Not enough storage to save the photo", e)
            }
            throw CameraException(CameraErrorCode.SAVE_FAILED, "Could not write the photo", e)
        }
    }

    private fun isOutOfSpace(e: Throwable): Boolean {
        var t: Throwable? = e
        while (t != null) {
            if (t is ErrnoException && t.errno == OsConstants.ENOSPC) return true
            if (t.message?.contains("ENOSPC") == true || t.message?.contains("No space left") == true) return true
            t = t.cause
        }
        return false
    }

    companion object {
        const val ALBUM = "PoseCam"
        private const val TAG = "PoseCam/MediaSaver"
    }
}
