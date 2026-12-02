import 'dart:async';
import 'dart:ui';

import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';

/// Test double for the native engine. Emits the same event sequences as CameraEngine.kt
/// (closed → opening → previewing on open; capturing → previewing on capture).
class FakeCameraService implements CameraService {
  FakeCameraService({
    this.permission = PermissionStatus.granted,
    this.requestResult = PermissionStatus.granted,
    List<CameraInfo>? cameras,
  }) : cameras = cameras ?? [backCamera(), frontCamera()];

  PermissionStatus permission;
  PermissionStatus requestResult;
  List<CameraInfo> cameras;

  /// When set, `open` throws it (once) instead of opening.
  CameraError? openError;

  /// When set, `open` waits for this before completing (to simulate slow opens).
  Completer<void>? openGate;

  /// When set, `capture` waits for this before "saving".
  Completer<void>? saveGate;
  CameraError? captureError;

  final calls = <String>[];
  final _events = StreamController<CameraEvent>.broadcast(sync: true);
  String? openCameraId;
  int _captureCount = 0;

  void emit(CameraEvent e) => _events.add(e);

  @override
  Stream<CameraEvent> get events => _events.stream;

  @override
  Future<PermissionStatus> checkPermission() async {
    calls.add('checkPermission');
    return permission;
  }

  @override
  Future<PermissionStatus> requestPermission() async {
    calls.add('requestPermission');
    permission = requestResult;
    return requestResult;
  }

  @override
  Future<void> openAppSettings() async => calls.add('openAppSettings');

  @override
  Future<List<CameraInfo>> getCameras() async {
    calls.add('getCameras');
    return cameras;
  }

  @override
  Future<CameraOpenInfo> open(String cameraId, {CaptureAspect aspect = CaptureAspect.ratio4x3}) async {
    calls.add('open:$cameraId:${aspect.wire}');
    if (openCameraId != null) emit(const CameraStateEvent('closed', null));
    emit(const CameraStateEvent('opening', null));
    final gate = openGate;
    if (gate != null) await gate.future;
    final error = openError;
    if (error != null) {
      openError = null;
      emit(const CameraStateEvent('closed', null));
      emit(const CameraStateEvent('error', null));
      throw error;
    }
    openCameraId = cameraId;
    final info = openInfo(cameraId, aspect);
    emit(CameraStateEvent('previewing', info));
    return info;
  }

  @override
  Future<void> close() async {
    calls.add('close');
    if (openCameraId != null) emit(const CameraStateEvent('closed', null));
    openCameraId = null;
  }

  @override
  Future<CaptureResult> capture() async {
    calls.add('capture');
    if (openCameraId == null) throw const CameraError(CameraErrorCode.invalidState, 'closed');
    emit(const CameraStateEvent('capturing', null));
    final error = captureError;
    if (error != null) {
      captureError = null;
      emit(const CameraStateEvent('previewing', null));
      throw error;
    }
    // Image captured: native returns to previewing before the save completes.
    emit(const CameraStateEvent('previewing', null));
    final gate = saveGate;
    if (gate != null) await gate.future;
    _captureCount++;
    return CaptureResult(
      uri: 'content://media/external/images/media/$_captureCount',
      displayName: 'PoseCam_20261202_221530${_captureCount > 1 ? '_${_captureCount - 1}' : ''}.jpg',
      width: 4080,
      height: 3060,
      sizeBytes: 5000000,
      jpegOrientation: 90,
      exifOrientation: 6,
    );
  }

  static CameraOpenInfo openInfo(String cameraId, CaptureAspect aspect) => CameraOpenInfo(
        cameraId: cameraId,
        aspect: aspect,
        textureId: 1,
        previewSize: aspect == CaptureAspect.ratio16x9 ? const Size(1920, 1080) : const Size(1440, 1080),
        stillSize: aspect == CaptureAspect.ratio16x9 ? const Size(4080, 2296) : const Size(4080, 3060),
        sensorOrientation: cameraId == '1' ? 270 : 90,
        facing: cameraId == '1' ? CameraFacing.front : CameraFacing.back,
        handlesCropAndRotation: false,
      );

  static CameraInfo backCamera() => CameraInfo.fromMap({
        'id': '0',
        'facing': 'back',
        'sensorOrientation': 90,
        'equivalentFocalLengthMm': 24.0,
        'jpegSizes': [
          [4080, 3060],
          [4080, 2296],
        ],
        'previewSizes': [
          [1440, 1080],
          [1920, 1080],
        ],
      });

  static CameraInfo frontCamera() => CameraInfo.fromMap({
        'id': '1',
        'facing': 'front',
        'sensorOrientation': 270,
        'equivalentFocalLengthMm': 27.0,
        'jpegSizes': [
          [3264, 2448],
        ],
        'previewSizes': [
          [1440, 1080],
        ],
      });
}
