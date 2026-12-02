package com.posecam.app.camera

import android.hardware.camera2.CameraMetadata
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class CameraSettingsTest {

    private fun caps(
        manual: Boolean = true,
        priority: List<Int> = emptyList(),
        flash: Boolean = true,
        minFocus: Float = 10f,
        kelvin: IntRange? = null,
        zoom: ClosedFloatingPointRange<Float>? = 0.6f..10f,
    ) = CameraCapabilities(
        id = "0", facing = CameraCapabilities.Facing.BACK, sensorOrientation = 90, hardwareLevel = "full",
        isLogicalMultiCamera = false, physicalCameraIds = emptyList(), pixelArraySize = Dim(4000, 3000),
        sensorPhysicalSizeMm = null, focalLengthsMm = listOf(4.2f), equivalentFocalLengthMm = 24f,
        jpegSizes = listOf(Dim(4000, 3000)), jpegHighResolutionSizes = emptyList(), previewSizes = listOf(Dim(1440, 1080)),
        rawSizes = emptyList(), supportsRaw = false, supportsManualSensor = manual, supportsManualPostProcessing = false,
        isoRange = if (manual) 50..3200 else null, exposureTimeRangeNs = if (manual) 100_000L..1_000_000_000L else null,
        exposureCompensationRange = -12..12, exposureCompensationStep = 1.0 / 6, minFocusDistanceDiopters = minFocus,
        focusDistanceCalibration = "approximate",
        afModes = listOf(CameraMetadata.CONTROL_AF_MODE_OFF, CameraMetadata.CONTROL_AF_MODE_AUTO, CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE),
        aeModes = listOf(CameraMetadata.CONTROL_AE_MODE_ON, CameraMetadata.CONTROL_AE_MODE_ON_AUTO_FLASH),
        awbModes = listOf(CameraMetadata.CONTROL_AWB_MODE_AUTO, CameraMetadata.CONTROL_AWB_MODE_DAYLIGHT),
        hasFlash = flash, opticalStabilizationModes = emptyList(), videoStabilizationModes = emptyList(),
        noiseReductionModes = emptyList(), edgeModes = emptyList(), zoomRatioRange = zoom, maxDigitalZoom = 8f,
        maxAfRegions = 1, maxAeRegions = 1, activeArraySize = null,
        aePriorityModes = priority, colorTemperatureRange = kelvin,
    )

    @Test
    fun clampsNumericValuesToSupportedRanges() {
        val s = CameraSettings(zoomRatio = 50f, evIndex = 40, iso = 100_000, exposureNs = 10L,
            focusMode = CameraSettings.FocusMode.MANUAL, focusDistance = 99f).validated(caps())
        assertEquals(10f, s.zoomRatio)
        assertEquals(12, s.evIndex)
        assertEquals(3200, s.iso)
        assertEquals(100_000L, s.exposureNs)
        assertEquals(10f, s.focusDistance)
    }

    @Test
    fun digitalZoomRangeWhenNoZoomRatio() {
        assertEquals(1f, CameraSettings(zoomRatio = 0.5f).validated(caps(zoom = null)).zoomRatio)
        assertEquals(8f, CameraSettings(zoomRatio = 20f).validated(caps(zoom = null)).zoomRatio)
    }

    @Test
    fun unsupportedFeaturesAreRejectedNotFaked() {
        fun code(block: () -> Unit) = assertThrows(CameraException::class.java, block).code
        assertEquals(CameraErrorCode.UNSUPPORTED, code { CameraSettings(iso = 400).validated(caps(manual = false)) })
        assertEquals(CameraErrorCode.UNSUPPORTED, code { CameraSettings(exposureNs = 1_000_000).validated(caps(manual = false)) })
        assertEquals(CameraErrorCode.UNSUPPORTED, code { CameraSettings(flash = CameraSettings.FlashSetting.ON).validated(caps(flash = false)) })
        assertEquals(CameraErrorCode.UNSUPPORTED, code {
            CameraSettings(focusMode = CameraSettings.FocusMode.MANUAL).validated(caps(minFocus = 0f))
        })
        assertEquals(CameraErrorCode.UNSUPPORTED, code { CameraSettings(kelvin = 5000).validated(caps()) })
        assertEquals(CameraErrorCode.UNSUPPORTED, code {
            CameraSettings(awbMode = CameraMetadata.CONTROL_AWB_MODE_TWILIGHT).validated(caps())
        })
    }

    @Test
    fun flashCannotFireWithManualExposureButTorchCan() {
        assertThrows(CameraException::class.java) {
            CameraSettings(iso = 400, flash = CameraSettings.FlashSetting.AUTO).validated(caps())
        }
        assertEquals(CameraSettings.FlashSetting.TORCH,
            CameraSettings(iso = 400, flash = CameraSettings.FlashSetting.TORCH).validated(caps()).flash)
    }

    @Test
    fun isoPriorityAllowsManualIsoWithoutManualSensor() {
        val c = caps(manual = false, priority = listOf(CameraCapabilities.PRIORITY_SENSITIVITY))
        val s = CameraSettings(iso = 800).validated(c)
        assertEquals(CaptureRequestFactory.AeStrategy.ISO_PRIORITY, CaptureRequestFactory.aeStrategy(s, c))
        assertEquals(CaptureRequestFactory.Derived(), CaptureRequestFactory.derive(s, c, 100, 1_000_000))
    }

    @Test
    fun manualIsoWithoutPriorityFreezesCurrentAutoShutter() {
        val c = caps()
        val s = CameraSettings(iso = 800).validated(c)
        assertEquals(CaptureRequestFactory.AeStrategy.MANUAL, CaptureRequestFactory.aeStrategy(s, c))
        val d = CaptureRequestFactory.derive(s, c, liveIso = 200, liveExposureNs = 8_000_000)
        assertNull(d.iso)
        assertEquals(8_000_000L, d.exposureNs)
    }

    @Test
    fun manualShutterWithoutPriorityFreezesCurrentAutoIso() {
        val d = CaptureRequestFactory.derive(CameraSettings(exposureNs = 4_000_000), caps(), liveIso = 640, liveExposureNs = null)
        assertEquals(640, d.iso)
        assertNull(d.exposureNs)
    }

    @Test
    fun autoExposureHasNothingDerived() {
        val c = caps()
        assertEquals(CaptureRequestFactory.AeStrategy.AUTO, CaptureRequestFactory.aeStrategy(CameraSettings(), c))
        assertEquals(CaptureRequestFactory.Derived(), CaptureRequestFactory.derive(CameraSettings(), c, 100, 1))
    }

    @Test
    fun mergeTreatsNullAsAutoAndAbsentAsUnchanged() {
        val base = CameraSettings(iso = 400, exposureNs = 1_000_000, evIndex = 3)
        val m = base.merge(mapOf("iso" to null, "zoomRatio" to 2.0))
        assertNull(m.iso)
        assertEquals(1_000_000L, m.exposureNs)
        assertEquals(3, m.evIndex)
        assertEquals(2f, m.zoomRatio)
        assertThrows(CameraException::class.java) { base.merge(mapOf("flash" to "laser")) }
    }

    @Test
    fun focusPointOnlyKeptInPointMode() {
        val s = CameraSettings(focusMode = CameraSettings.FocusMode.CONTINUOUS, focusPointX = 0.3f, focusPointY = 0.4f).validated(caps())
        assertNull(s.focusPointX)
        val p = CameraSettings(focusMode = CameraSettings.FocusMode.POINT, focusPointX = 1.4f, focusPointY = 0.4f).validated(caps())
        assertEquals(1f, p.focusPointX)
        assertTrue(p.focusPointY == 0.4f)
    }
}
