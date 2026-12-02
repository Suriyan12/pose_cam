package com.posecam.app.camera

import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.MeteringRectangle
import android.graphics.Rect
import android.os.Build

/**
 * Translates validated [CameraSettings] into CaptureRequest keys. Used for both the repeating
 * preview request and the still request, so what the user sees is what gets captured.
 *
 * Only keys the camera supports are set (callers pass settings already validated against the
 * same [CameraCapabilities]).
 */
object CaptureRequestFactory {

    /**
     * Values frozen when the user picks only one of ISO/shutter on a camera without the matching
     * AE priority mode: AE must then be fully off, so the other value is held at what auto
     * exposure had chosen at that moment (reported to the UI as "fixed").
     */
    data class Derived(val iso: Int? = null, val exposureNs: Long? = null)

    /** Which AE strategy [settings] needs on [caps]. */
    enum class AeStrategy { AUTO, ISO_PRIORITY, EXPOSURE_PRIORITY, MANUAL }

    fun aeStrategy(s: CameraSettings, caps: CameraCapabilities): AeStrategy = when {
        s.iso == null && s.exposureNs == null -> AeStrategy.AUTO
        s.iso != null && s.exposureNs != null -> AeStrategy.MANUAL
        s.iso != null && caps.supportsIsoPriority -> AeStrategy.ISO_PRIORITY
        s.exposureNs != null && caps.supportsExposurePriority -> AeStrategy.EXPOSURE_PRIORITY
        else -> AeStrategy.MANUAL
    }

    /** Values to freeze for [AeStrategy.MANUAL] when the user set only one of ISO/shutter. */
    fun derive(s: CameraSettings, caps: CameraCapabilities, liveIso: Int?, liveExposureNs: Long?): Derived {
        if (aeStrategy(s, caps) != AeStrategy.MANUAL) return Derived()
        val iso = if (s.iso == null) {
            (liveIso ?: DEFAULT_ISO).let { v -> caps.isoRange?.let { v.coerceIn(it.first, it.last) } ?: v }
        } else null
        val exp = if (s.exposureNs == null) {
            (liveExposureNs ?: DEFAULT_EXPOSURE_NS).let { v -> caps.exposureTimeRangeNs?.let { v.coerceIn(it.first, it.last) } ?: v }
        } else null
        return Derived(iso, exp)
    }

    fun apply(
        b: CaptureRequest.Builder,
        s: CameraSettings,
        caps: CameraCapabilities,
        derived: Derived,
        stream: Dim,
    ) {
        b.set(CaptureRequest.CONTROL_MODE, CameraMetadata.CONTROL_MODE_AUTO)
        applyZoom(b, s, caps)
        applyExposure(b, s, caps, derived)
        applyFocus(b, s, caps, stream)
        applyWhiteBalance(b, s, caps)

        // Optical stabilization improves stills and costs nothing in field of view.
        if (CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_ON in caps.opticalStabilizationModes) {
            b.set(CaptureRequest.LENS_OPTICAL_STABILIZATION_MODE, CameraMetadata.LENS_OPTICAL_STABILIZATION_MODE_ON)
        }
        // Electronic stabilization crops the preview, which would break preview == photo framing.
        if (CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_OFF in caps.videoStabilizationModes) {
            b.set(CaptureRequest.CONTROL_VIDEO_STABILIZATION_MODE, CameraMetadata.CONTROL_VIDEO_STABILIZATION_MODE_OFF)
        }
    }

    private fun applyZoom(b: CaptureRequest.Builder, s: CameraSettings, caps: CameraCapabilities) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && caps.zoomRatioRange != null) {
            b.set(CaptureRequest.CONTROL_ZOOM_RATIO, s.zoomRatio)
        } else {
            val active = caps.activeArraySize ?: return
            val r = CameraMath.cropRegionForZoom(active.width(), active.height(), s.zoomRatio)
            b.set(CaptureRequest.SCALER_CROP_REGION, Rect(r.left, r.top, r.right, r.bottom))
        }
    }

    private fun applyExposure(b: CaptureRequest.Builder, s: CameraSettings, caps: CameraCapabilities, d: Derived) {
        val priorityAvailable = Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA && caps.aePriorityModes.isNotEmpty()
        val strategy = aeStrategy(s, caps)
        val flashAe = when (s.flash) {
            CameraSettings.FlashSetting.AUTO -> CameraMetadata.CONTROL_AE_MODE_ON_AUTO_FLASH
            CameraSettings.FlashSetting.ON -> CameraMetadata.CONTROL_AE_MODE_ON_ALWAYS_FLASH
            else -> CameraMetadata.CONTROL_AE_MODE_ON
        }
        when (strategy) {
            AeStrategy.AUTO -> {
                b.set(CaptureRequest.CONTROL_AE_MODE, if (flashAe in caps.aeModes) flashAe else CameraMetadata.CONTROL_AE_MODE_ON)
                if (priorityAvailable) b.set(CaptureRequest.CONTROL_AE_PRIORITY_MODE, CameraMetadata.CONTROL_AE_PRIORITY_MODE_OFF)
            }
            AeStrategy.ISO_PRIORITY -> {
                b.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
                b.set(CaptureRequest.CONTROL_AE_PRIORITY_MODE, CameraMetadata.CONTROL_AE_PRIORITY_MODE_SENSOR_SENSITIVITY_PRIORITY)
                b.set(CaptureRequest.SENSOR_SENSITIVITY, s.iso)
            }
            AeStrategy.EXPOSURE_PRIORITY -> {
                b.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_ON)
                b.set(CaptureRequest.CONTROL_AE_PRIORITY_MODE, CameraMetadata.CONTROL_AE_PRIORITY_MODE_SENSOR_EXPOSURE_TIME_PRIORITY)
                b.set(CaptureRequest.SENSOR_EXPOSURE_TIME, s.exposureNs)
            }
            AeStrategy.MANUAL -> {
                val iso = s.iso ?: d.iso ?: DEFAULT_ISO
                val exp = s.exposureNs ?: d.exposureNs ?: DEFAULT_EXPOSURE_NS
                b.set(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
                if (priorityAvailable) b.set(CaptureRequest.CONTROL_AE_PRIORITY_MODE, CameraMetadata.CONTROL_AE_PRIORITY_MODE_OFF)
                b.set(CaptureRequest.SENSOR_SENSITIVITY, iso)
                b.set(CaptureRequest.SENSOR_EXPOSURE_TIME, exp)
                // The HAL raises this to the stream's minimum frame duration if needed.
                b.set(CaptureRequest.SENSOR_FRAME_DURATION, exp)
            }
        }
        if (strategy != AeStrategy.MANUAL) {
            b.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, s.evIndex)
            b.set(CaptureRequest.CONTROL_AE_LOCK, s.aeAfLock)
        }
        b.set(
            CaptureRequest.FLASH_MODE,
            if (s.flash == CameraSettings.FlashSetting.TORCH) CameraMetadata.FLASH_MODE_TORCH else CameraMetadata.FLASH_MODE_OFF,
        )
    }

    private fun applyFocus(b: CaptureRequest.Builder, s: CameraSettings, caps: CameraCapabilities, stream: Dim) {
        val continuous = when {
            CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE in caps.afModes -> CameraMetadata.CONTROL_AF_MODE_CONTINUOUS_PICTURE
            CameraMetadata.CONTROL_AF_MODE_AUTO in caps.afModes -> CameraMetadata.CONTROL_AF_MODE_AUTO
            else -> CameraMetadata.CONTROL_AF_MODE_OFF
        }
        var afRegion: Array<MeteringRectangle>? = null
        var aeRegion: Array<MeteringRectangle>? = null
        when (s.focusMode) {
            CameraSettings.FocusMode.CONTINUOUS -> b.set(CaptureRequest.CONTROL_AF_MODE, continuous)
            CameraSettings.FocusMode.MANUAL -> {
                b.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_OFF)
                b.set(CaptureRequest.LENS_FOCUS_DISTANCE, s.focusDistance ?: 0f)
            }
            CameraSettings.FocusMode.POINT -> {
                val region = meteringRegion(s, caps, stream)
                if (caps.supportsTapToFocus) {
                    b.set(CaptureRequest.CONTROL_AF_MODE, CameraMetadata.CONTROL_AF_MODE_AUTO)
                    afRegion = region
                } else {
                    b.set(CaptureRequest.CONTROL_AF_MODE, continuous)
                }
                if (caps.maxAeRegions > 0) aeRegion = region
            }
        }
        if (caps.maxAfRegions > 0) b.set(CaptureRequest.CONTROL_AF_REGIONS, afRegion)
        if (caps.maxAeRegions > 0) b.set(CaptureRequest.CONTROL_AE_REGIONS, aeRegion)
    }

    private fun meteringRegion(s: CameraSettings, caps: CameraCapabilities, stream: Dim): Array<MeteringRectangle>? {
        val active = caps.activeArraySize ?: return null
        val u = s.focusPointX ?: return null
        val v = s.focusPointY ?: return null
        val useZoomRatio = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && caps.zoomRatioRange != null
        val field = if (useZoomRatio) {
            CameraMath.IRect(0, 0, active.width(), active.height())
        } else {
            CameraMath.cropRegionForZoom(active.width(), active.height(), s.zoomRatio)
        }
        val r = CameraMath.meteringRect(u, v, caps.sensorOrientation, field, stream.width, stream.height)
        return arrayOf(MeteringRectangle(r.left, r.top, r.width, r.height, MeteringRectangle.METERING_WEIGHT_MAX - 1))
    }

    private fun applyWhiteBalance(b: CaptureRequest.Builder, s: CameraSettings, caps: CameraCapabilities) {
        val kelvin = s.kelvin
        if (kelvin != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA && caps.colorTemperatureRange != null) {
            b.set(CaptureRequest.CONTROL_AWB_MODE, CameraMetadata.CONTROL_AWB_MODE_OFF)
            b.set(CaptureRequest.COLOR_CORRECTION_MODE, CameraMetadata.COLOR_CORRECTION_MODE_CCT)
            b.set(CaptureRequest.COLOR_CORRECTION_COLOR_TEMPERATURE, kelvin)
            b.set(CaptureRequest.COLOR_CORRECTION_COLOR_TINT, 0)
        } else {
            // With AWB on, the HAL owns colour correction; the mode key is ignored.
            b.set(CaptureRequest.CONTROL_AWB_MODE, s.awbMode)
        }
    }

    const val DEFAULT_ISO = 100
    const val DEFAULT_EXPOSURE_NS = 16_666_667L // 1/60 s
}
