package com.posecam.app.camera

import android.hardware.camera2.CameraMetadata

/**
 * User-controlled capture settings. Immutable; every change goes through [validated] against the
 * open camera's [CameraCapabilities] before it reaches a CaptureRequest.
 *
 * `null` for [iso] / [exposureNs] means automatic. The engine reports back what was actually
 * applied (e.g. when manual ISO forces a fixed shutter on cameras without ISO-priority AE).
 */
data class CameraSettings(
    val zoomRatio: Float = 1f,
    val evIndex: Int = 0,
    val iso: Int? = null,
    val exposureNs: Long? = null,
    val focusMode: FocusMode = FocusMode.CONTINUOUS,
    /** Normalized point (0..1, upright preview coordinates) for [FocusMode.POINT]. */
    val focusPointX: Float? = null,
    val focusPointY: Float? = null,
    /** Diopters (0 = infinity) for [FocusMode.MANUAL]. */
    val focusDistance: Float? = null,
    /** AE/AF lock: freezes exposure (AE_LOCK) and focus. */
    val aeAfLock: Boolean = false,
    val awbMode: Int = CameraMetadata.CONTROL_AWB_MODE_AUTO,
    /** Manual white balance in Kelvin (CCT colour correction, API 36+ where supported). */
    val kelvin: Int? = null,
    val flash: FlashSetting = FlashSetting.OFF,
) {
    enum class FocusMode(val wire: String) { CONTINUOUS("continuous"), POINT("point"), MANUAL("manual") }

    enum class FlashSetting(val wire: String) { OFF("off"), AUTO("auto"), ON("on"), TORCH("torch") }

    val manualExposure: Boolean get() = iso != null || exposureNs != null

    fun toMap(): Map<String, Any?> = mapOf(
        "zoomRatio" to zoomRatio.toDouble(),
        "evIndex" to evIndex,
        "iso" to iso,
        "exposureNs" to exposureNs,
        "focusMode" to focusMode.wire,
        "focusPointX" to focusPointX?.toDouble(),
        "focusPointY" to focusPointY?.toDouble(),
        "focusDistance" to focusDistance?.toDouble(),
        "aeAfLock" to aeAfLock,
        "awbMode" to awbMode,
        "kelvin" to kelvin,
        "flash" to flash.wire,
    )

    /**
     * Applies a partial update from Dart. Keys present with a null value reset that setting to
     * automatic; absent keys keep their current value.
     */
    fun merge(update: Map<String, Any?>): CameraSettings {
        var s = this
        fun has(k: String) = update.containsKey(k)
        if (has("zoomRatio")) s = s.copy(zoomRatio = (update["zoomRatio"] as Number?)?.toFloat() ?: 1f)
        if (has("evIndex")) s = s.copy(evIndex = (update["evIndex"] as Number?)?.toInt() ?: 0)
        if (has("iso")) s = s.copy(iso = (update["iso"] as Number?)?.toInt())
        if (has("exposureNs")) s = s.copy(exposureNs = (update["exposureNs"] as Number?)?.toLong())
        if (has("focusMode")) s = s.copy(focusMode = FocusMode.entries.firstOrNull { it.wire == update["focusMode"] }
            ?: throw CameraException(CameraErrorCode.INVALID_ARGUMENT, "Unknown focus mode ${update["focusMode"]}"))
        if (has("focusDistance")) s = s.copy(focusDistance = (update["focusDistance"] as Number?)?.toFloat())
        if (has("focusPointX")) s = s.copy(focusPointX = (update["focusPointX"] as Number?)?.toFloat())
        if (has("focusPointY")) s = s.copy(focusPointY = (update["focusPointY"] as Number?)?.toFloat())
        if (has("aeAfLock")) s = s.copy(aeAfLock = update["aeAfLock"] == true)
        if (has("awbMode")) s = s.copy(awbMode = (update["awbMode"] as Number?)?.toInt() ?: CameraMetadata.CONTROL_AWB_MODE_AUTO)
        if (has("kelvin")) s = s.copy(kelvin = (update["kelvin"] as Number?)?.toInt())
        if (has("flash")) s = s.copy(flash = FlashSetting.entries.firstOrNull { it.wire == update["flash"] }
            ?: throw CameraException(CameraErrorCode.INVALID_ARGUMENT, "Unknown flash mode ${update["flash"]}"))
        return s
    }

    /**
     * Returns these settings made valid for [caps]: numeric values are clamped to the supported
     * ranges; requesting a feature the camera does not have throws
     * [CameraErrorCode.UNSUPPORTED] so the UI can tell the user instead of pretending.
     */
    fun validated(caps: CameraCapabilities): CameraSettings {
        val zoom = caps.zoomRatioRange?.let { zoomRatio.coerceIn(it.start, it.endInclusive) }
            ?: zoomRatio.coerceIn(1f, maxOf(1f, caps.maxDigitalZoom))

        val ev = caps.exposureCompensationRange?.let { evIndex.coerceIn(it.first, it.last) } ?: 0

        if (iso != null && !caps.supportsManualSensor && !caps.supportsIsoPriority) {
            throw unsupported("Manual ISO is not supported by this camera")
        }
        if (exposureNs != null && !caps.supportsManualSensor && !caps.supportsExposurePriority) {
            throw unsupported("Manual shutter speed is not supported by this camera")
        }
        val isoV = iso?.let { v -> caps.isoRange?.let { v.coerceIn(it.first, it.last) } ?: v }
        val expV = exposureNs?.let { v -> caps.exposureTimeRangeNs?.let { v.coerceIn(it.first, it.last) } ?: v }

        if (focusMode == FocusMode.MANUAL && !caps.supportsManualFocus) throw unsupported("Manual focus is not supported by this camera")
        if (focusMode == FocusMode.POINT && !caps.supportsTapToFocus && !caps.supportsTapToMeter) {
            throw unsupported("Tap to focus is not supported by this camera")
        }
        val dist = if (focusMode == FocusMode.MANUAL) (focusDistance ?: 0f).coerceIn(0f, caps.minFocusDistanceDiopters) else null
        val px = focusPointX?.coerceIn(0f, 1f)
        val py = focusPointY?.coerceIn(0f, 1f)

        if (awbMode !in caps.awbModes && awbMode != CameraMetadata.CONTROL_AWB_MODE_AUTO) {
            throw unsupported("This white balance preset is not supported by this camera")
        }
        if (kelvin != null && caps.colorTemperatureRange == null) throw unsupported("Manual white balance temperature is not supported by this camera")
        val k = kelvin?.let { v -> caps.colorTemperatureRange?.let { v.coerceIn(it.first, it.last) } }

        if (flash != FlashSetting.OFF && !caps.hasFlash) throw unsupported("This camera has no flash")
        if ((flash == FlashSetting.AUTO || flash == FlashSetting.ON) && (isoV != null || expV != null)) {
            throw unsupported("Flash cannot fire with manual exposure. Use torch, or return ISO and shutter to Auto.")
        }

        return copy(
            zoomRatio = zoom, evIndex = ev, iso = isoV, exposureNs = expV,
            focusDistance = dist, focusPointX = if (focusMode == FocusMode.POINT) px else null,
            focusPointY = if (focusMode == FocusMode.POINT) py else null, kelvin = k,
        )
    }

    private fun unsupported(msg: String) = CameraException(CameraErrorCode.UNSUPPORTED, msg)
}
