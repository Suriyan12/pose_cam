package com.posecam.app.camera

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CameraMathTest {

    private val jpegSizes = listOf(
        Dim(4000, 3000), // 4:3, 12 MP
        Dim(4000, 2250), // 16:9
        Dim(3000, 3000), // 1:1
        Dim(4080, 3060), // 4:3, 12.5 MP (largest 4:3)
        Dim(1920, 1080),
        Dim(640, 480),
    )

    @Test
    fun stillSize_picksLargestOfRequestedAspect() {
        assertEquals(Dim(4080, 3060), CameraMath.selectStillSize(jpegSizes, CaptureAspect.RATIO_4_3))
        assertEquals(Dim(4000, 2250), CameraMath.selectStillSize(jpegSizes, CaptureAspect.RATIO_16_9))
        assertEquals(Dim(3000, 3000), CameraMath.selectStillSize(jpegSizes, CaptureAspect.RATIO_1_1))
    }

    @Test
    fun stillSize_sensorAspectIsOverallLargest_noArtificialCap() {
        val huge = jpegSizes + Dim(8160, 6120) // 50 MP
        assertEquals(Dim(8160, 6120), CameraMath.selectStillSize(huge, CaptureAspect.SENSOR))
        assertEquals(Dim(8160, 6120), CameraMath.selectStillSize(huge, CaptureAspect.RATIO_4_3))
    }

    @Test
    fun stillSize_fallsBackToLargestWhenAspectMissing() {
        val only43 = listOf(Dim(4000, 3000), Dim(640, 480))
        assertEquals(Dim(4000, 3000), CameraMath.selectStillSize(only43, CaptureAspect.RATIO_1_1))
        assertNull(CameraMath.selectStillSize(emptyList(), CaptureAspect.RATIO_4_3))
    }

    @Test
    fun previewSize_matchesStillAspectWithinCap() {
        val previews = listOf(Dim(3840, 2160), Dim(1920, 1440), Dim(1920, 1080), Dim(1440, 1080), Dim(1280, 960), Dim(640, 480))
        assertEquals(Dim(1920, 1440), CameraMath.selectPreviewSize(previews, Dim(4080, 3060)))
        assertEquals(Dim(1920, 1080), CameraMath.selectPreviewSize(previews, Dim(4000, 2250)))
    }

    @Test
    fun previewSize_closestAspectWhenNoExactMatch() {
        val previews = listOf(Dim(1920, 1080), Dim(1280, 960), Dim(640, 480))
        val chosen = CameraMath.selectPreviewSize(previews, Dim(3000, 3000))!!
        assertTrue(chosen == Dim(1280, 960) || chosen == Dim(640, 480))
        assertEquals(Dim(1280, 960), chosen) // closest aspect, then largest
    }

    @Test
    fun roundToQuadrant() {
        assertEquals(0, CameraMath.roundToQuadrant(0))
        assertEquals(0, CameraMath.roundToQuadrant(44))
        assertEquals(90, CameraMath.roundToQuadrant(45))
        assertEquals(90, CameraMath.roundToQuadrant(134))
        assertEquals(180, CameraMath.roundToQuadrant(180))
        assertEquals(270, CameraMath.roundToQuadrant(300))
        assertEquals(0, CameraMath.roundToQuadrant(359))
    }

    @Test
    fun jpegOrientation_backCamera() {
        assertEquals(90, CameraMath.jpegOrientation(90, 0, frontFacing = false))
        assertEquals(180, CameraMath.jpegOrientation(90, 90, frontFacing = false))
        assertEquals(0, CameraMath.jpegOrientation(90, 270, frontFacing = false))
    }

    @Test
    fun jpegOrientation_frontCamera() {
        assertEquals(270, CameraMath.jpegOrientation(270, 0, frontFacing = true))
        assertEquals(180, CameraMath.jpegOrientation(270, 90, frontFacing = true))
        assertEquals(0, CameraMath.jpegOrientation(270, 270, frontFacing = true))
    }

    @Test
    fun equivalentFocalLength_typicalMainCamera() {
        // 1/1.3" sensor ~ 9.8 x 7.4 mm with a 6.9 mm lens is roughly a 24 mm equivalent.
        val eq = CameraMath.equivalentFocalLength(6.9f, 9.8f, 7.4f)
        assertTrue("was $eq", eq in 23f..25f)
    }

    @Test
    fun captureAspect_fromWireDefaultsTo4x3() {
        assertEquals(CaptureAspect.RATIO_16_9, CaptureAspect.fromWire("16:9"))
        assertEquals(CaptureAspect.RATIO_4_3, CaptureAspect.fromWire(null))
        assertEquals(CaptureAspect.RATIO_4_3, CaptureAspect.fromWire("bogus"))
    }
}
