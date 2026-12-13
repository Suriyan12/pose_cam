import 'package:flutter/services.dart';

import '../../core/errors/camera_error.dart';
import 'camera_models.dart';

/// Thin typed wrapper over the native Camera2 engine's platform channels.
/// All failures are thrown as [CameraError].
class CameraService {
  CameraService({
    this._methods = const MethodChannel('posecam/camera'),
    this._events = const EventChannel('posecam/camera/events'),
  });

  final MethodChannel _methods;
  final EventChannel _events;

  Stream<CameraEvent>? _eventStream;

  /// Broadcast stream of native engine events.
  Stream<CameraEvent> get events => _eventStream ??= _events
      .receiveBroadcastStream()
      .map((e) => CameraEvent.fromMap(e as Map<Object?, Object?>))
      .where((e) => e != null)
      .cast<CameraEvent>();

  Future<List<CameraInfo>> getCameras() async {
    final list = await _invoke<List<Object?>>('getCameras');
    return [for (final m in list ?? const []) CameraInfo.fromMap(m as Map<Object?, Object?>)];
  }

  Future<PermissionStatus> checkPermission() async =>
      PermissionStatus.fromWire(await _invoke<String>('checkPermission'));

  Future<PermissionStatus> requestPermission() async =>
      PermissionStatus.fromWire(await _invoke<String>('requestPermission'));

  Future<void> openAppSettings() => _invoke<void>('openAppSettings');

  /// Opens [cameraId]. [stillSize] selects an explicit capture resolution (sensor orientation);
  /// otherwise the largest size of [aspect] is used.
  Future<CameraOpenInfo> open(
    String cameraId, {
    CaptureAspect aspect = CaptureAspect.ratio4x3,
    Size? stillSize,
    bool raw = false,
    bool poseAnalysis = false,
  }) async {
    final m = await _invoke<Map<Object?, Object?>>('open', {
      'cameraId': cameraId,
      'aspect': aspect.wire,
      'raw': raw,
      'poseAnalysis': poseAnalysis,
      if (stillSize != null) 'stillWidth': stillSize.width.toInt(),
      if (stillSize != null) 'stillHeight': stillSize.height.toInt(),
    });
    return CameraOpenInfo.fromMap(m!);
  }

  /// Applies a partial settings update (a key with a null value means "automatic").
  /// Returns what the engine actually applied.
  Future<CameraSettings> updateSettings(Map<String, Object?> update) async =>
      CameraSettings.fromMap((await _invoke<Map<Object?, Object?>>('updateSettings', update))!);

  /// Focus and meter at a normalized point of the upright preview.
  Future<CameraSettings> focusAt(Offset point) async =>
      CameraSettings.fromMap((await _invoke<Map<Object?, Object?>>('focusAt', {'x': point.dx, 'y': point.dy}))!);

  Future<CameraSettings> resetFocus() async =>
      CameraSettings.fromMap((await _invoke<Map<Object?, Object?>>('resetFocus'))!);

  /// Releases the camera. [keepSettings] keeps the user's settings for the next open of the same
  /// camera (used while another screen briefly covers the camera).
  Future<void> close({bool keepSettings = false}) => _invoke<void>('close', {'keepSettings': keepSettings});

  /// Starts/stops live pose detection (only works while the session has pose analysis).
  Future<void> setPoseDetection(bool enabled) => _invoke<void>('setPoseDetection', {'enabled': enabled});

  Future<CaptureResult> capture() async {
    final m = await _invoke<Map<Object?, Object?>>('capture');
    return CaptureResult.fromMap(m!);
  }

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _methods.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw CameraError.fromPlatform(e);
    } on MissingPluginException catch (e) {
      throw CameraError(CameraErrorCode.unknown, e.message);
    }
  }
}
