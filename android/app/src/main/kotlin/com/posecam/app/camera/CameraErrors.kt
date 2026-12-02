package com.posecam.app.camera

/**
 * Closed set of error codes shared with Dart (mirrored by `CameraErrorCode` in
 * lib/core/errors/camera_error.dart). Keep both lists in sync.
 */
enum class CameraErrorCode(val wire: String) {
    PERMISSION_DENIED("permissionDenied"),
    NO_CAMERA("noCamera"),
    CAMERA_NOT_FOUND("cameraNotFound"),
    CAMERA_IN_USE("cameraInUse"),
    MAX_CAMERAS_IN_USE("maxCamerasInUse"),
    CAMERA_DISABLED("cameraDisabled"),
    CAMERA_DEVICE("cameraDevice"),
    CAMERA_SERVICE("cameraService"),
    DISCONNECTED("disconnected"),
    SESSION_CONFIGURATION("sessionConfiguration"),
    INVALID_STATE("invalidState"),
    INVALID_ARGUMENT("invalidArgument"),
    UNSUPPORTED("unsupported"),
    CAPTURE_FAILED("captureFailed"),
    SAVE_FAILED("saveFailed"),
    INSUFFICIENT_STORAGE("insufficientStorage"),
    UNKNOWN("unknown"),
}

class CameraException(
    val code: CameraErrorCode,
    message: String,
    cause: Throwable? = null,
) : Exception(message, cause)
