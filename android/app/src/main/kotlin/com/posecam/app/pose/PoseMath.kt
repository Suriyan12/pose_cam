package com.posecam.app.pose

import com.posecam.app.camera.CameraMath
import com.posecam.app.camera.Dim
import java.nio.ByteBuffer
import kotlin.math.abs

/** Pure helpers for pose analysis (no Android types, unit-tested on the JVM). */
object PoseMath {
    /** ML Kit / BlazePose landmark count. */
    const val LANDMARKS = 33

    /** Longest edge of the analysis frames. Pose detection needs far less than the preview. */
    const val MAX_ANALYSIS_EDGE = 640

    /**
     * Analysis stream size: same aspect as the preview (so landmarks map 1:1 onto the preview
     * rect), largest whose long edge is at most [maxEdge]. Falls back to the smallest size of
     * that aspect, then to the closest aspect.
     */
    fun selectAnalysisSize(available: List<Dim>, preview: Dim, maxEdge: Int = MAX_ANALYSIS_EDGE): Dim? {
        if (available.isEmpty()) return null
        val same = available.filter { CameraMath.matchesAspect(it, preview.aspect) }
        val small = same.filter { maxOf(it.width, it.height) <= maxEdge }
        return small.maxByOrNull { it.area }
            ?: same.minByOrNull { it.area }
            ?: available.filter { maxOf(it.width, it.height) <= maxEdge }
                .minByOrNull { abs(it.aspect - preview.aspect) * 1e9 - it.area }
            ?: available.minByOrNull { it.area }
    }

    /** Frame size after rotating by [rotationDegrees] clockwise (what the detector reports in). */
    fun uprightSize(width: Int, height: Int, rotationDegrees: Int): Dim =
        if (rotationDegrees % 180 != 0) Dim(height, width) else Dim(width, height)

    /**
     * Copies a YUV_420_888 image (any row/pixel strides) into [out] as NV21
     * (full Y plane, then interleaved V/U at half resolution). [out] must hold w*h*3/2 bytes.
     */
    fun yuv420ToNv21(
        width: Int, height: Int,
        y: ByteBuffer, yRowStride: Int,
        u: ByteBuffer, v: ByteBuffer, uvRowStride: Int, uvPixelStride: Int,
        out: ByteArray,
    ) {
        require(out.size >= width * height * 3 / 2) { "NV21 buffer too small" }
        var o = 0
        for (row in 0 until height) {
            val start = row * yRowStride
            for (col in 0 until width) out[o++] = y.get(start + col)
        }
        val cw = width / 2
        val ch = height / 2
        for (row in 0 until ch) {
            val start = row * uvRowStride
            for (col in 0 until cw) {
                val i = start + col * uvPixelStride
                out[o++] = v.get(i)
                out[o++] = u.get(i)
            }
        }
    }

    /**
     * Packs landmarks as [x, y, likelihood] triples, with x/y normalized to the upright frame
     * (0..1, may fall slightly outside for points just out of frame).
     */
    fun pack(points: List<Triple<Float, Float, Float>>, frame: Dim): DoubleArray {
        val out = DoubleArray(points.size * 3)
        points.forEachIndexed { i, (x, y, l) ->
            out[i * 3] = x.toDouble() / frame.width
            out[i * 3 + 1] = y.toDouble() / frame.height
            out[i * 3 + 2] = l.toDouble()
        }
        return out
    }
}
