import 'dart:async';
import 'package:flutter/painting.dart';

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

  /// Settings keys the fake camera rejects as unsupported (message mimics the engine).
  Set<String> unsupportedKeys = {};

  /// Current applied settings (as the engine would report them).
  CameraSettings settings = const CameraSettings();
  final settingsUpdates = <Map<String, Object?>>[];

  /// When set, `updateSettings` waits for it (to test coalescing).
  Completer<void>? settingsGate;

  final calls = <String>[];

  /// RAW stream configured in the current session.
  bool rawActive = false;

  /// Whether the last open asked for pose analysis, and the last setPoseDetection value.
  bool poseAnalysisActive = false;
  bool poseDetection = false;

  /// When set, DNG saving "fails" with this code (JPEG still saved).
  String? rawError;
  bool? keptSettingsOnClose;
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
  Future<CameraOpenInfo> open(
    String cameraId, {
    CaptureAspect aspect = CaptureAspect.ratio4x3,
    Size? stillSize,
    bool raw = false,
    bool poseAnalysis = false,
  }) async {
    calls.add('open:$cameraId:${aspect.wire}${stillSize == null ? '' : ':${stillSize.width.toInt()}x${stillSize.height.toInt()}'}'
        '${raw ? ':raw' : ''}${poseAnalysis ? ':pose' : ''}');
    poseAnalysisActive = poseAnalysis;
    final supportsRaw = cameras.any((c) => c.id == cameraId && c.supportsRaw);
    rawActive = raw && supportsRaw;
    if (openCameraId != null && openCameraId != cameraId) settings = const CameraSettings();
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
    final info = openInfo(cameraId, aspect, settings: settings, stillSize: stillSize, raw: rawActive, poseAnalysis: poseAnalysis);
    emit(CameraStateEvent('previewing', info));
    return info;
  }

  @override
  Future<void> setPoseDetection(bool enabled) async {
    poseDetection = enabled;
  }

  @override
  Future<void> close({bool keepSettings = false}) async {
    calls.add('close');
    if (!keepSettings) settings = const CameraSettings();
    keptSettingsOnClose = keepSettings;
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
      rawUri: rawActive && rawError == null ? 'content://media/external/images/media/${_captureCount + 1000}' : null,
      rawDisplayName: rawActive && rawError == null ? 'PoseCam_20261202_221530.dng' : null,
      rawWidth: rawActive ? 4080 : null,
      rawHeight: rawActive ? 3060 : null,
      rawError: rawActive ? rawError : null,
    );
  }

  @override
  Future<CameraSettings> updateSettings(Map<String, Object?> update) async {
    calls.add('updateSettings');
    settingsUpdates.add(update);
    final gate = settingsGate;
    if (gate != null) await gate.future;
    for (final k in update.keys) {
      if (unsupportedKeys.contains(k)) {
        throw CameraError(CameraErrorCode.unsupported, 'Manual $k is not supported by this camera');
      }
    }
    settings = _merge(settings, update);
    return settings;
  }

  @override
  Future<CameraSettings> focusAt(Offset point) async {
    calls.add('focusAt:${point.dx.toStringAsFixed(2)},${point.dy.toStringAsFixed(2)}');
    settings = _merge(settings, {'focusMode': 'point', 'focusPointX': point.dx, 'focusPointY': point.dy, 'aeAfLock': false});
    return settings;
  }

  @override
  Future<CameraSettings> resetFocus() async {
    calls.add('resetFocus');
    settings = _merge(settings, {'focusMode': 'continuous', 'focusPointX': null, 'focusPointY': null, 'aeAfLock': false});
    return settings;
  }

  static CameraSettings _merge(CameraSettings s, Map<String, Object?> u) {
    Object? pick(String k, Object? current) => u.containsKey(k) ? u[k] : current;
    final derivedExposure = u.containsKey('iso') && u['iso'] != null && pick('exposureNs', s.exposureNs) == null ? 10000000 : null;
    return CameraSettings.fromMap({
      'zoomRatio': pick('zoomRatio', s.zoomRatio),
      'evIndex': pick('evIndex', s.evIndex),
      'iso': pick('iso', s.iso),
      'exposureNs': pick('exposureNs', s.exposureNs),
      'focusMode': pick('focusMode', s.focusMode.name),
      'focusPointX': pick('focusPointX', s.focusPoint?.dx),
      'focusPointY': pick('focusPointY', s.focusPoint?.dy),
      'focusDistance': pick('focusDistance', s.focusDistance),
      'aeAfLock': pick('aeAfLock', s.aeAfLock),
      'awbMode': pick('awbMode', s.awbMode),
      'kelvin': pick('kelvin', s.kelvin),
      'flash': pick('flash', s.flash.name),
      'derivedExposureNs': derivedExposure,
    });
  }

  static CameraOpenInfo openInfo(String cameraId, CaptureAspect aspect,
          {CameraSettings settings = const CameraSettings(), Size? stillSize, bool raw = false, bool poseAnalysis = false}) =>
      CameraOpenInfo(
        cameraId: cameraId,
        aspect: aspect,
        textureId: 1,
        settings: settings,
        rawSize: raw ? const Size(4080, 3060) : null,
        poseAnalysis: poseAnalysis,
        previewSize: aspect == CaptureAspect.ratio16x9 ? const Size(1920, 1080) : const Size(1440, 1080),
        stillSize: stillSize ?? (aspect == CaptureAspect.ratio16x9 ? const Size(4080, 2296) : const Size(4080, 3060)),
        sensorOrientation: cameraId == '1' ? 270 : 90,
        facing: cameraId == '1' ? CameraFacing.front : CameraFacing.back,
        handlesCropAndRotation: false,
      );

  static CameraInfo backCamera() => CameraInfo.fromMap({
        'id': '0',
        'facing': 'back',
        'sensorOrientation': 90,
        'equivalentFocalLengthMm': 24.0,
        'hasFlash': true,
        'supportsRaw': true,
        'supportsManualSensor': true,
        'supportsManualFocus': true,
        'supportsTapToFocus': true,
        'supportsTapToMeter': true,
        'maxAfRegions': 1,
        'isoRange': [50, 3200],
        'exposureTimeRangeNs': [100000, 1000000000],
        'exposureCompensationRange': [-12, 12],
        'exposureCompensationStep': 1 / 6,
        'minFocusDistanceDiopters': 10.0,
        'awbModes': [1, 2, 3, 5, 6],
        'zoomRatioRange': [0.6, 10.0],
        'jpegHighResolutionSizes': [
          [8160, 6120],
        ],
        'jpegSizes': [
          [4080, 3060],
          [4080, 2296],
          [3000, 3000],
          [2048, 1536],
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
