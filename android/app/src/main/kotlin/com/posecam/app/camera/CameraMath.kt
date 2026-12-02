package com.posecam.app.camera

import kotlin.math.abs

/** Plain width/height pair so selection logic can be unit-tested without android.util.Size. */
data class Dim(val width: Int, val height: Int) {
    val area: Long get() = width.toLong() * height.toLong()

    /** Aspect ratio as long side / short side, independent of orientation. */
    val aspect: Double
        get() = maxOf(width, height).toDouble() / minOf(width, height).toDouble()

    override fun toString() = "${width}x$height"
}

/** Aspect ratios offered for still capture. `ratio` is long side / short side. */
enum class CaptureAspect(val wire: String, val ratio: Double?) {
    RATIO_4_3("4:3", 4.0 / 3.0),
    RATIO_16_9("16:9", 16.0 / 9.0),
    RATIO_1_1("1:1", 1.0),

    /** The sensor's native aspect: the largest output regardless of ratio. */
    SENSOR("sensor", null);

    companion object {
        fun fromWire(value: String?): CaptureAspect =
            entries.firstOrNull { it.wire == value } ?: RATIO_4_3
    }
}

object CameraMath {
    private const val ASPECT_TOLERANCE = 0.02

    /** Preview streams larger than this cost bandwidth without visible benefit on a phone screen. */
    val MAX_PREVIEW = Dim(1920, 1440)

    fun matchesAspect(size: Dim, ratio: Double): Boolean = abs(size.aspect - ratio) <= ASPECT_TOLERANCE

    /**
     * Largest still size for [aspect]. No artificial resolution cap: if the camera offers a
     * matching size, the biggest one wins. If no size matches the requested ratio, falls back to
     * the overall largest size (callers report the actual size back to the UI).
     */
    fun selectStillSize(available: List<Dim>, aspect: CaptureAspect): Dim? {
        if (available.isEmpty()) return null
        val ratio = aspect.ratio
        val candidates = if (ratio == null) available else available.filter { matchesAspect(it, ratio) }
        return (candidates.ifEmpty { available }).maxByOrNull { it.area }
    }

    /**
     * Preview size with the same aspect ratio as the still output (so the preview shows the same
     * field of view the photo will contain), as large as possible up to [MAX_PREVIEW].
     */
    fun selectPreviewSize(available: List<Dim>, still: Dim, max: Dim = MAX_PREVIEW): Dim? {
        if (available.isEmpty()) return null
        val maxLong = maxOf(max.width, max.height)
        val maxShort = minOf(max.width, max.height)
        val fits = available.filter {
            maxOf(it.width, it.height) <= maxLong && minOf(it.width, it.height) <= maxShort
        }
        val sameAspect = fits.filter { matchesAspect(it, still.aspect) }
        return sameAspect.maxByOrNull { it.area }
            ?: fits.minByOrNull { abs(it.aspect - still.aspect) * 1e9 - it.area }
            ?: available.minByOrNull { it.area }
    }

    /** Rounds a raw OrientationEventListener angle to 0/90/180/270. */
    fun roundToQuadrant(degrees: Int): Int = (((degrees + 45) / 90) * 90) % 360

    /**
     * JPEG_ORIENTATION for a capture, from the camera's sensor orientation and the device's
     * physical rotation (degrees clockwise from natural orientation), per the CaptureRequest
     * JPEG_ORIENTATION documentation.
     */
    fun jpegOrientation(sensorOrientation: Int, deviceDegrees: Int, frontFacing: Boolean): Int {
        val device = roundToQuadrant(((deviceDegrees % 360) + 360) % 360)
        val signed = if (frontFacing) -device else device
        return ((sensorOrientation + signed) % 360 + 360) % 360
    }

    /** 35mm-equivalent focal length from a focal length and the sensor's physical size (mm). */
    fun equivalentFocalLength(focalLengthMm: Float, sensorWidthMm: Float, sensorHeightMm: Float): Float {
        val diagonal = kotlin.math.sqrt(sensorWidthMm * sensorWidthMm + sensorHeightMm * sensorHeightMm)
        if (diagonal <= 0f) return 0f
        return focalLengthMm * (43.266f / diagonal)
    }
}
