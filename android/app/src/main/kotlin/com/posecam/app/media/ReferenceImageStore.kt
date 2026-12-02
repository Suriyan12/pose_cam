package com.posecam.app.media

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

class ReferenceImageException(val code: String, message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * Turns a picked image (any size, any EXIF orientation) into a display-ready private copy in
 * app storage: upright, at most [MAX_EDGE] px on its long edge. The overlay never needs more
 * than ~2x screen resolution, and a bounded size keeps 50–200 MP references from exhausting
 * memory. These copies are app-private and never leave the device.
 */
class ReferenceImageStore(private val resolver: ContentResolver, filesDir: File) {

    data class Reference(val path: String, val width: Int, val height: Int, val modifiedMs: Long) {
        fun toMap(): Map<String, Any> = mapOf("path" to path, "width" to width, "height" to height, "modifiedMs" to modifiedMs)
    }

    private val dir = File(filesDir, DIR_NAME)

    /** Must be called off the main thread. */
    fun import(uri: Uri): Reference {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open(uri).use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw ReferenceImageException(UNSUPPORTED, "Not a decodable image (${bounds.outMimeType})")
        }
        val orientation = try {
            open(uri).use { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) }
        } catch (e: IOException) {
            ExifInterface.ORIENTATION_NORMAL
        }

        val sample = sampleSizeFor(bounds.outWidth, bounds.outHeight, MAX_EDGE)
        val decoded = try {
            open(uri).use {
                BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
            }
        } catch (e: OutOfMemoryError) {
            throw ReferenceImageException(TOO_LARGE, "Not enough memory to load this image", e)
        } ?: throw ReferenceImageException(UNSUPPORTED, "Could not decode image")

        val target = targetSize(decoded.width, decoded.height, MAX_EDGE)
        val matrix = Matrix().apply {
            postScale(target.first.toFloat() / decoded.width, target.second.toFloat() / decoded.height)
            applyExifOrientation(this, orientation)
        }
        val upright = try {
            Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        } catch (e: OutOfMemoryError) {
            decoded.recycle()
            throw ReferenceImageException(TOO_LARGE, "Not enough memory to load this image", e)
        }
        if (upright !== decoded) decoded.recycle()

        dir.mkdirs()
        val keepAlpha = upright.hasAlpha()
        val file = File(dir, "ref_${System.currentTimeMillis()}.${if (keepAlpha) "png" else "jpg"}")
        try {
            FileOutputStream(file).use { out ->
                val ok = if (keepAlpha) upright.compress(Bitmap.CompressFormat.PNG, 100, out)
                else upright.compress(Bitmap.CompressFormat.JPEG, 92, out)
                if (!ok) throw IOException("Bitmap.compress returned false")
            }
        } catch (e: IOException) {
            file.delete()
            throw ReferenceImageException(SAVE_FAILED, "Could not store the reference image", e)
        } finally {
            upright.recycle()
        }
        prune()
        val result = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, result)
        Log.i(TAG, "Imported reference ${bounds.outWidth}x${bounds.outHeight} (exif $orientation) -> ${result.outWidth}x${result.outHeight}")
        return Reference(file.path, result.outWidth, result.outHeight, file.lastModified())
    }

    /** Recent references, newest first. */
    fun list(): List<Reference> = files().mapNotNull { f ->
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(f.path, o)
        if (o.outWidth > 0) Reference(f.path, o.outWidth, o.outHeight, f.lastModified()) else null
    }

    /** Deletes a stored reference. Only files inside the reference directory can be deleted. */
    fun delete(path: String): Boolean {
        val file = File(path).canonicalFile
        if (file.parentFile != dir.canonicalFile) throw ReferenceImageException(INVALID, "Not a PoseCam reference")
        return file.delete()
    }

    /** Marks a reference as most recently used (moves it to the front of the list). */
    fun touch(path: String) {
        val file = File(path).canonicalFile
        if (file.parentFile == dir.canonicalFile && file.exists()) file.setLastModified(System.currentTimeMillis())
    }

    private fun files(): List<File> =
        (dir.listFiles { f -> f.isFile && (f.name.endsWith(".jpg") || f.name.endsWith(".png")) } ?: emptyArray())
            .sortedByDescending { it.lastModified() }

    private fun prune() {
        files().drop(MAX_RECENT).forEach { it.delete() }
    }

    private fun open(uri: Uri) = resolver.openInputStream(uri)
        ?: throw ReferenceImageException(UNREADABLE, "Could not open the selected image")

    companion object {
        private const val TAG = "PoseCam/Reference"
        private const val DIR_NAME = "references"
        const val MAX_EDGE = 2560
        const val MAX_RECENT = 12

        const val UNSUPPORTED = "unsupportedImage"
        const val TOO_LARGE = "imageTooLarge"
        const val UNREADABLE = "unreadableImage"
        const val SAVE_FAILED = "saveFailed"
        const val INVALID = "invalidArgument"

        /** Largest power-of-two subsample that keeps the long edge >= maxEdge (or 1). */
        fun sampleSizeFor(width: Int, height: Int, maxEdge: Int): Int {
            var sample = 1
            val longEdge = max(width, height)
            while (longEdge / (sample * 2) >= maxEdge) sample *= 2
            return sample
        }

        /** Size with the long edge clamped to maxEdge, preserving aspect. Never upscales. */
        fun targetSize(width: Int, height: Int, maxEdge: Int): Pair<Int, Int> {
            val longEdge = max(width, height)
            if (longEdge <= maxEdge) return width to height
            val scale = maxEdge.toDouble() / longEdge
            return max(1, (width * scale).roundToInt()) to max(1, (height * scale).roundToInt())
        }

        /** Appends the rotation/flip described by an EXIF orientation to [m]. */
        fun applyExifOrientation(m: Matrix, orientation: Int) {
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.postScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> m.postRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> m.postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { m.postRotate(90f); m.postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_90 -> m.postRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> { m.postRotate(-90f); m.postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_270 -> m.postRotate(270f)
                else -> Unit
            }
        }
    }
}
