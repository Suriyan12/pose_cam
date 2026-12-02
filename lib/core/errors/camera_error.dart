import 'package:flutter/services.dart';

/// Mirrors `CameraErrorCode` in android/.../camera/CameraErrors.kt. Keep both lists in sync.
enum CameraErrorCode {
  permissionDenied,
  noCamera,
  cameraNotFound,
  cameraInUse,
  maxCamerasInUse,
  cameraDisabled,
  cameraDevice,
  cameraService,
  disconnected,
  sessionConfiguration,
  invalidState,
  invalidArgument,
  unsupported,
  captureFailed,
  saveFailed,
  insufficientStorage,
  unknown;

  static CameraErrorCode fromWire(String? code) =>
      CameraErrorCode.values.firstWhere((e) => e.name == code, orElse: () => CameraErrorCode.unknown);
}

class CameraError implements Exception {
  const CameraError(this.code, [this.details]);

  factory CameraError.fromPlatform(PlatformException e) =>
      CameraError(CameraErrorCode.fromWire(e.code), e.message);

  final CameraErrorCode code;

  /// Technical detail for logs. Not shown to users.
  final String? details;

  /// Understandable message for the user.
  String get userMessage => switch (code) {
        CameraErrorCode.permissionDenied => 'PoseCam needs camera access to take photos.',
        CameraErrorCode.noCamera => 'No camera was found on this device.',
        CameraErrorCode.cameraNotFound => 'The selected camera is not available.',
        CameraErrorCode.cameraInUse => 'The camera is being used by another app. Close it and try again.',
        CameraErrorCode.maxCamerasInUse => 'Too many cameras are open. Close other camera apps and try again.',
        CameraErrorCode.cameraDisabled => 'The camera is disabled on this device (device policy).',
        CameraErrorCode.cameraDevice => 'The camera stopped responding. Try reopening it.',
        CameraErrorCode.cameraService => 'The camera service failed. Restarting the device may help.',
        CameraErrorCode.disconnected => 'The camera was disconnected or taken by another app.',
        CameraErrorCode.sessionConfiguration => 'The camera could not be configured with these settings.',
        CameraErrorCode.invalidState => 'The camera is not ready yet.',
        CameraErrorCode.invalidArgument => 'Invalid camera setting.',
        CameraErrorCode.unsupported => 'This camera does not support that setting.',
        CameraErrorCode.captureFailed => 'The photo could not be captured. Please try again.',
        CameraErrorCode.saveFailed => 'The photo could not be saved to the gallery.',
        CameraErrorCode.insufficientStorage => 'Not enough storage space to save the photo.',
        CameraErrorCode.unknown => 'An unexpected camera error occurred.',
      };

  @override
  String toString() => 'CameraError(${code.name}${details == null ? '' : ': $details'})';
}
