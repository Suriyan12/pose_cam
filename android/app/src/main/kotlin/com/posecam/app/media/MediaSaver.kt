package com.posecam.app.media

import android.content.ContentResolver
import android.content.ContentValues
import android.net.Uri
import android.os.Environment
import android.os.StatFs
import android.provider.MediaStore
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import com.posecam.app.camera.CameraErrorCode
import com.posecam.app.camera.CameraException
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Saves captures into the shared Pictures/PoseCam album through MediaStore (scoped storage,
 * API 29+, no storage permission). JPEG bytes are written exactly as produced by the camera HAL;
 * DNGs are written by DngCreator straight into the MediaStore stream.
 *
 * [storageProbe] is any directory on the primary shared-storage volume (used for free-space
 * checks before a capture starts).
 */
class MediaSaver(private val resolver: ContentResolver, private val storageProbe: File?) {

    data class Saved(val uri: Uri, val displayName: String, val sizeBytes: Long)

    private val namer = BaseNamer()

    /** Unique `PoseCam_yyyyMMdd_HHmmss[_n]` base name shared by a capture's JPEG and DNG. */
    fun nextBaseName(now: Date = Date()): String = namer.next(now)

    /** Free bytes on the shared-storage volume, or null if it cannot be determined. */
    fun availableBytes(): Long? = try {
        storageProbe?.let { StatFs(it.path).availableBytes }
    } catch (e: IllegalArgumentException) {
        Log.w(TAG, "StatFs failed", e)
        null
    }

    fun saveImage(bytes: ByteArray, baseName: String, mimeType: String, extension: String, dateTakenMs: Long): Saved =
        saveWith(baseName, mimeType, extension, dateTakenMs) { it.write(bytes) }

    /**
     * Creates a new image row and lets [write] stream the file. The row is inserted with
     * IS_PENDING=1 so other apps never see a half-written file; on any failure the row is
     * deleted and a typed error is thrown.
     */
    fun saveWith(
        baseName: String,
        mimeType: String,
        extension: String,
        dateTakenMs: Long,
        write: (OutputStream) -> Unit,
    ): Saved {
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
            val counting = CountingStream(
                resolver.openOutputStream(uri, "w") ?: throw IOException("No output stream for $uri"),
            )
            counting.use(write)
            val publish = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            resolver.update(uri, publish, null, null)
            return Saved(uri, displayName, counting.count)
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

    private class CountingStream(private val out: OutputStream) : OutputStream() {
        var count = 0L
            private set

        override fun write(b: Int) {
            out.write(b)
            count++
        }

        override fun write(b: ByteArray, off: Int, len: Int) {
            out.write(b, off, len)
            count += len
        }

        override fun flush() = out.flush()
        override fun close() = out.close()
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

        /** Safety margin kept free for the system and other apps. */
        const val RESERVE_BYTES = 50L * 1024 * 1024

        /**
         * Conservative worst-case size of one capture: quality-100 JPEGs can approach ~1 byte per
         * pixel on detailed scenes; DNG stores 16-bit raw samples (2 bytes per pixel) plus metadata.
         */
        fun requiredBytes(stillPixels: Long, rawPixels: Long?): Long =
            stillPixels + (rawPixels?.let { it * 2 + 1_000_000 } ?: 0L) + RESERVE_BYTES

        /** Unknown free space never blocks a capture (writing still reports ENOSPC if it happens). */
        fun hasRoom(availableBytes: Long?, requiredBytes: Long): Boolean =
            availableBytes == null || availableBytes >= requiredBytes

        /** EXIF orientation constant (ExifInterface values) for a JPEG_ORIENTATION in degrees. */
        fun exifOrientationFor(degrees: Int): Int = when (((degrees % 360) + 360) % 360) {
            90 -> 6
            180 -> 3
            270 -> 8
            else -> 1
        }
    }
}

/** `PoseCam_yyyyMMdd_HHmmss`, with `_n` appended for further captures within the same second. */
class BaseNamer {
    private var lastBase: String? = null
    private var counter = 0

    @Synchronized
    fun next(now: Date): String {
        val base = "PoseCam_" + SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(now)
        return if (base == lastBase) {
            counter++
            "${base}_$counter"
        } else {
            lastBase = base
            counter = 0
            base
        }
    }
}
