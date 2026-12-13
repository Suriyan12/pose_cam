package com.posecam.app.pose

import com.posecam.app.camera.Dim
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer

class PoseMathTest {
    @Test
    fun analysisSizeMatchesPreviewAspectAndStaysSmall() {
        val sizes = listOf(Dim(4080, 3060), Dim(1920, 1080), Dim(1440, 1080), Dim(640, 480), Dim(640, 360), Dim(320, 240), Dim(176, 144))
        assertEquals(Dim(640, 480), PoseMath.selectAnalysisSize(sizes, Dim(1440, 1080)))
        assertEquals(Dim(640, 360), PoseMath.selectAnalysisSize(sizes, Dim(1920, 1080)))
        // No small size of that aspect: smallest of the same aspect rather than a distorted one.
        assertEquals(Dim(1080, 1080), PoseMath.selectAnalysisSize(listOf(Dim(1080, 1080), Dim(2160, 2160), Dim(640, 480)), Dim(1088, 1088)))
        // No size of that aspect at all: closest aspect among the small ones.
        assertEquals(Dim(640, 360), PoseMath.selectAnalysisSize(listOf(Dim(640, 480), Dim(640, 360)), Dim(2000, 1000)))
        assertEquals(null, PoseMath.selectAnalysisSize(emptyList(), Dim(1440, 1080)))
    }

    @Test
    fun uprightSizeSwapsForQuarterTurns() {
        assertEquals(Dim(480, 640), PoseMath.uprightSize(640, 480, 90))
        assertEquals(Dim(480, 640), PoseMath.uprightSize(640, 480, 270))
        assertEquals(Dim(640, 480), PoseMath.uprightSize(640, 480, 180))
    }

    @Test
    fun yuvToNv21HandlesRowPaddingAndInterleavedChroma() {
        // 4x2 image; Y rows padded to 6 bytes; chroma 2x1 with pixel stride 2 (semi-planar,
        // like most phones) and row stride 4.
        val y = ByteBuffer.wrap(byteArrayOf(1, 2, 3, 4, 0, 0, 5, 6, 7, 8, 0, 0))
        val uv = byteArrayOf(10, 20, 11, 21) // U V U V
        val u = ByteBuffer.wrap(uv)
        val v = ByteBuffer.wrap(uv, 1, 3).slice()
        val out = ByteArray(4 * 2 * 3 / 2)
        PoseMath.yuv420ToNv21(4, 2, y, 6, u, v, 4, 2, out)
        assertArrayEquals(byteArrayOf(1, 2, 3, 4, 5, 6, 7, 8, 20, 10, 21, 11), out)
    }

    @Test
    fun yuvToNv21HandlesPlanarChroma() {
        val y = ByteBuffer.wrap(ByteArray(4) { (it + 1).toByte() })
        val u = ByteBuffer.wrap(byteArrayOf(30))
        val v = ByteBuffer.wrap(byteArrayOf(40))
        val out = ByteArray(6)
        PoseMath.yuv420ToNv21(2, 2, y, 2, u, v, 1, 1, out)
        assertArrayEquals(byteArrayOf(1, 2, 3, 4, 40, 30), out)
    }

    @Test
    fun packNormalizesToTheUprightFrame() {
        val packed = PoseMath.pack(listOf(Triple(240f, 320f, 0.9f), Triple(0f, 640f, 0.1f)), Dim(480, 640))
        assertArrayEquals(doubleArrayOf(0.5, 0.5, 0.9f.toDouble(), 0.0, 1.0, 0.1f.toDouble()), packed, 1e-9)
    }
}
