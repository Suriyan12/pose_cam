import 'package:flutter/foundation.dart';

import '../../core/errors/camera_error.dart';
import 'camera_models.dart';

enum CameraStatus {
  /// Checking permission / enumerating cameras.
  initializing,
  permissionDenied,
  permissionPermanentlyDenied,
  noCamera,

  /// Native engine is opening a camera / configuring the session.
  opening,

  /// Preview running; ready to capture.
  ready,

  /// Shutter pressed: focus/exposure lock and still capture in progress.
  capturing,

  /// Camera released (app in background, screen covered, or closed).
  closed,

  /// Camera failed; [CameraState.error] says why. Recoverable via retry.
  error,
}

const Object _keep = Object();

@immutable
class CameraState {
  const CameraState({
    this.status = CameraStatus.initializing,
    this.cameras = const [],
    this.cameraId,
    this.aspect = CaptureAspect.ratio4x3,
    this.openInfo,
    this.error,
    this.pendingSaves = 0,
    this.lastCapture,
    this.deviceOrientation = 0,
  });

  final CameraStatus status;
  final List<CameraInfo> cameras;

  /// Camera the user selected (may still be opening).
  final String? cameraId;
  final CaptureAspect aspect;

  /// What the native engine actually configured for the open camera.
  final CameraOpenInfo? openInfo;
  final CameraError? error;

  /// Captures taken but not yet written to the gallery.
  final int pendingSaves;
  final CaptureResult? lastCapture;

  /// Physical device rotation (0/90/180/270) for rotating icons in the portrait-locked UI.
  final int deviceOrientation;

  CameraInfo? get selectedCamera {
    for (final c in cameras) {
      if (c.id == cameraId) return c;
    }
    return null;
  }

  bool get canCapture => status == CameraStatus.ready;

  /// Switching/aspect changes are allowed while previewing (not mid-capture).
  bool get canReconfigure => status == CameraStatus.ready || status == CameraStatus.error || status == CameraStatus.closed;

  bool get hasFrontAndBack =>
      cameras.any((c) => c.facing == CameraFacing.front) && cameras.any((c) => c.facing != CameraFacing.front);

  CameraState copyWith({
    CameraStatus? status,
    List<CameraInfo>? cameras,
    Object? cameraId = _keep,
    CaptureAspect? aspect,
    Object? openInfo = _keep,
    Object? error = _keep,
    int? pendingSaves,
    Object? lastCapture = _keep,
    int? deviceOrientation,
  }) =>
      CameraState(
        status: status ?? this.status,
        cameras: cameras ?? this.cameras,
        cameraId: identical(cameraId, _keep) ? this.cameraId : cameraId as String?,
        aspect: aspect ?? this.aspect,
        openInfo: identical(openInfo, _keep) ? this.openInfo : openInfo as CameraOpenInfo?,
        error: identical(error, _keep) ? this.error : error as CameraError?,
        pendingSaves: pendingSaves ?? this.pendingSaves,
        lastCapture: identical(lastCapture, _keep) ? this.lastCapture : lastCapture as CaptureResult?,
        deviceOrientation: deviceOrientation ?? this.deviceOrientation,
      );

  @override
  String toString() => 'CameraState($status, camera=$cameraId, aspect=${aspect.wire}, error=${error?.code.name}, '
      'pendingSaves=$pendingSaves)';
}
