package com.posecam.app.camera

import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA
import android.hardware.camera2.CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING
import android.hardware.camera2.CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR
import android.hardware.camera2.CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.params.StreamConfigurationMap
import android.os.Build
import android.util.Size

/**
 * Hardware capabilities of one camera, read from [CameraCharacteristics]. Everything the UI
 * shows is derived from this; nothing is assumed.
 */
data class CameraCapabilities(
    val id: String,
    val facing: Facing,
    val sensorOrientation: Int,
    val hardwareLevel: String,
    val isLogicalMultiCamera: Boolean,
    val physicalCameraIds: List<String>,
    val pixelArraySize: Dim?,
    val sensorPhysicalSizeMm: Pair<Float, Float>?,
    val focalLengthsMm: List<Float>,
    val equivalentFocalLengthMm: Float?,
    val jpegSizes: List<Dim>,
    val jpegHighResolutionSizes: List<Dim>,
    val previewSizes: List<Dim>,
    val rawSizes: List<Dim>,
    /** YUV_420_888 sizes (for the small pose-analysis stream). */
    val yuvSizes: List<Dim> = emptyList(),
    val supportsRaw: Boolean,
    val supportsManualSensor: Boolean,
    val supportsManualPostProcessing: Boolean,
    val isoRange: IntRange?,
    val exposureTimeRangeNs: LongRange?,
    val exposureCompensationRange: IntRange?,
    val exposureCompensationStep: Double?,
    val minFocusDistanceDiopters: Float,
    val focusDistanceCalibration: String,
    val afModes: List<Int>,
    val aeModes: List<Int>,
    val awbModes: List<Int>,
    val hasFlash: Boolean,
    val opticalStabilizationModes: List<Int>,
    val videoStabilizationModes: List<Int>,
    val noiseReductionModes: List<Int>,
    val edgeModes: List<Int>,
    val zoomRatioRange: ClosedFloatingPointRange<Float>?,
    val maxDigitalZoom: Float,
    val maxAfRegions: Int,
    val maxAeRegions: Int,
    val activeArraySize: android.graphics.Rect?,
    /** CONTROL_AE_AVAILABLE_PRIORITY_MODES (API 36+): ISO-priority / shutter-priority AE. */
    val aePriorityModes: List<Int> = emptyList(),
    /** COLOR_CORRECTION_AVAILABLE_MODES (API 36+). */
    val colorCorrectionModes: List<Int> = emptyList(),
    /** Kelvin range for CCT white balance (API 36+), null if unsupported. */
    val colorTemperatureRange: IntRange? = null,
) {
    enum class Facing(val wire: String) { BACK("back"), FRONT("front"), EXTERNAL("external") }

    val frontFacing: Boolean get() = facing == Facing.FRONT

    val supportsIsoPriority: Boolean get() = PRIORITY_SENSITIVITY in aePriorityModes
    val supportsExposurePriority: Boolean get() = PRIORITY_EXPOSURE_TIME in aePriorityModes

    /** LENS_FOCUS_DISTANCE is only meaningful with a focusable lens and AF_MODE_OFF. */
    val supportsManualFocus: Boolean get() = minFocusDistanceDiopters > 0f && CameraMetadata.CONTROL_AF_MODE_OFF in afModes

    /** Tap to focus needs single-shot AF and at least one AF metering region. */
    val supportsTapToFocus: Boolean get() = maxAfRegions > 0 && CameraMetadata.CONTROL_AF_MODE_AUTO in afModes

    /** Tap to meter (exposure region) without AF regions, e.g. fixed-focus front cameras. */
    val supportsTapToMeter: Boolean get() = maxAeRegions > 0

    /** Largest JPEG size including high-resolution (non-burst) sizes. */
    val maxJpegSize: Dim? get() = (jpegSizes + jpegHighResolutionSizes).maxByOrNull { it.area }

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "facing" to facing.wire,
        "sensorOrientation" to sensorOrientation,
        "hardwareLevel" to hardwareLevel,
        "isLogicalMultiCamera" to isLogicalMultiCamera,
        "physicalCameraIds" to physicalCameraIds,
        "pixelArraySize" to pixelArraySize?.toWire(),
        "sensorPhysicalSizeMm" to sensorPhysicalSizeMm?.let { listOf(it.first.toDouble(), it.second.toDouble()) },
        "focalLengthsMm" to focalLengthsMm.map { it.toDouble() },
        "equivalentFocalLengthMm" to equivalentFocalLengthMm?.toDouble(),
        "jpegSizes" to jpegSizes.map { it.toWire() },
        "jpegHighResolutionSizes" to jpegHighResolutionSizes.map { it.toWire() },
        "previewSizes" to previewSizes.map { it.toWire() },
        "rawSizes" to rawSizes.map { it.toWire() },
        "supportsRaw" to supportsRaw,
        "supportsManualSensor" to supportsManualSensor,
        "supportsManualPostProcessing" to supportsManualPostProcessing,
        "isoRange" to isoRange?.let { listOf(it.first, it.last) },
        "exposureTimeRangeNs" to exposureTimeRangeNs?.let { listOf(it.first, it.last) },
        "exposureCompensationRange" to exposureCompensationRange?.let { listOf(it.first, it.last) },
        "exposureCompensationStep" to exposureCompensationStep,
        "minFocusDistanceDiopters" to minFocusDistanceDiopters.toDouble(),
        "focusDistanceCalibration" to focusDistanceCalibration,
        "afModes" to afModes,
        "aeModes" to aeModes,
        "awbModes" to awbModes,
        "hasFlash" to hasFlash,
        "opticalStabilizationModes" to opticalStabilizationModes,
        "videoStabilizationModes" to videoStabilizationModes,
        "noiseReductionModes" to noiseReductionModes,
        "edgeModes" to edgeModes,
        "zoomRatioRange" to zoomRatioRange?.let { listOf(it.start.toDouble(), it.endInclusive.toDouble()) },
        "maxDigitalZoom" to maxDigitalZoom.toDouble(),
        "maxAfRegions" to maxAfRegions,
        "maxAeRegions" to maxAeRegions,
        "supportsIsoPriority" to supportsIsoPriority,
        "supportsExposurePriority" to supportsExposurePriority,
        "supportsManualFocus" to supportsManualFocus,
        "supportsTapToFocus" to supportsTapToFocus,
        "supportsTapToMeter" to supportsTapToMeter,
        "colorTemperatureRange" to colorTemperatureRange?.let { listOf(it.first, it.last) },
    )

    companion object {
        const val PRIORITY_SENSITIVITY = 1 // CONTROL_AE_PRIORITY_MODE_SENSOR_SENSITIVITY_PRIORITY
        const val PRIORITY_EXPOSURE_TIME = 2 // CONTROL_AE_PRIORITY_MODE_SENSOR_EXPOSURE_TIME_PRIORITY

        fun from(id: String, c: CameraCharacteristics): CameraCapabilities {
            val map: StreamConfigurationMap? = c.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            val caps = c.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES)?.toSet() ?: emptySet()
            val facing = when (c.get(CameraCharacteristics.LENS_FACING)) {
                CameraMetadata.LENS_FACING_FRONT -> Facing.FRONT
                CameraMetadata.LENS_FACING_EXTERNAL -> Facing.EXTERNAL
                else -> Facing.BACK
            }
            val physicalSize = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
            val focalLengths = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.toList() ?: emptyList()
            val equivalent = if (physicalSize != null && focalLengths.isNotEmpty()) {
                CameraMath.equivalentFocalLength(focalLengths.first(), physicalSize.width, physicalSize.height)
            } else null
            val supportsRaw = REQUEST_AVAILABLE_CAPABILITIES_RAW in caps &&
                (map?.getOutputSizes(ImageFormat.RAW_SENSOR)?.isNotEmpty() == true)
            val manualSensor = REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR in caps
            val pixelArray = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
            val priorityModes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
                c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_PRIORITY_MODES)?.toList() ?: emptyList()
            } else emptyList()
            // ISO / exposure ranges are needed for manual sensor control and for priority AE.
            val isoControllable = manualSensor || PRIORITY_SENSITIVITY in priorityModes
            val exposureControllable = manualSensor || PRIORITY_EXPOSURE_TIME in priorityModes
            val ccModes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
                c.get(CameraCharacteristics.COLOR_CORRECTION_AVAILABLE_MODES)?.toList() ?: emptyList()
            } else emptyList()
            val zoomRange = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                c.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)?.let { it.lower..it.upper }
            } else null

            return CameraCapabilities(
                id = id,
                facing = facing,
                sensorOrientation = c.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0,
                hardwareLevel = hardwareLevelName(c.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)),
                isLogicalMultiCamera = REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA in caps,
                physicalCameraIds = c.physicalCameraIds.toList(),
                pixelArraySize = pixelArray?.let { Dim(it.width, it.height) },
                sensorPhysicalSizeMm = physicalSize?.let { it.width to it.height },
                focalLengthsMm = focalLengths,
                equivalentFocalLengthMm = equivalent,
                jpegSizes = map?.getOutputSizes(ImageFormat.JPEG).toDims(),
                jpegHighResolutionSizes = map?.getHighResolutionOutputSizes(ImageFormat.JPEG).toDims(),
                previewSizes = map?.getOutputSizes(SurfaceTexture::class.java).toDims(),
                yuvSizes = map?.getOutputSizes(ImageFormat.YUV_420_888).toDims(),
                rawSizes = if (supportsRaw) map.getOutputSizes(ImageFormat.RAW_SENSOR).toDims() else emptyList(),
                supportsRaw = supportsRaw,
                supportsManualSensor = manualSensor,
                supportsManualPostProcessing = REQUEST_AVAILABLE_CAPABILITIES_MANUAL_POST_PROCESSING in caps,
                isoRange = if (isoControllable) c.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE)?.let { it.lower..it.upper } else null,
                exposureTimeRangeNs = if (exposureControllable) c.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE)?.let { it.lower..it.upper } else null,
                exposureCompensationRange = c.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE)
                    ?.let { it.lower..it.upper }?.takeIf { it.first < it.last },
                exposureCompensationStep = c.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP)?.toDouble(),
                minFocusDistanceDiopters = c.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f,
                focusDistanceCalibration = when (c.get(CameraCharacteristics.LENS_INFO_FOCUS_DISTANCE_CALIBRATION)) {
                    CameraMetadata.LENS_INFO_FOCUS_DISTANCE_CALIBRATION_CALIBRATED -> "calibrated"
                    CameraMetadata.LENS_INFO_FOCUS_DISTANCE_CALIBRATION_APPROXIMATE -> "approximate"
                    else -> "uncalibrated"
                },
                afModes = c.get(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES)?.toList() ?: emptyList(),
                aeModes = c.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_MODES)?.toList() ?: emptyList(),
                awbModes = c.get(CameraCharacteristics.CONTROL_AWB_AVAILABLE_MODES)?.toList() ?: emptyList(),
                hasFlash = c.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true,
                opticalStabilizationModes = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_OPTICAL_STABILIZATION)?.toList() ?: emptyList(),
                videoStabilizationModes = c.get(CameraCharacteristics.CONTROL_AVAILABLE_VIDEO_STABILIZATION_MODES)?.toList() ?: emptyList(),
                noiseReductionModes = c.get(CameraCharacteristics.NOISE_REDUCTION_AVAILABLE_NOISE_REDUCTION_MODES)?.toList() ?: emptyList(),
                edgeModes = c.get(CameraCharacteristics.EDGE_AVAILABLE_EDGE_MODES)?.toList() ?: emptyList(),
                zoomRatioRange = zoomRange,
                maxDigitalZoom = c.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 1f,
                maxAfRegions = c.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0,
                maxAeRegions = c.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0,
                activeArraySize = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE),
                aePriorityModes = priorityModes,
                colorCorrectionModes = ccModes,
                colorTemperatureRange = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA &&
                    CameraMetadata.COLOR_CORRECTION_MODE_CCT in ccModes
                ) {
                    c.get(CameraCharacteristics.COLOR_CORRECTION_COLOR_TEMPERATURE_RANGE)?.let { it.lower..it.upper }
                } else null,
            )
        }

        private fun Array<Size>?.toDims(): List<Dim> =
            this?.map { Dim(it.width, it.height) }?.sortedByDescending { it.area } ?: emptyList()

        private fun hardwareLevelName(level: Int?): String = when (level) {
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "legacy"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "limited"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "full"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "level3"
            CameraMetadata.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "external"
            else -> "unknown"
        }
    }
}

internal fun Dim.toWire(): List<Int> = listOf(width, height)
