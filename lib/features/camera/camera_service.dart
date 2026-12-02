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

  Future<CameraOpenInfo> open(String cameraId, {CaptureAspect aspect = CaptureAspect.ratio4x3}) async {
    final m = await _invoke<Map<Object?, Object?>>('open', {'cameraId': cameraId, 'aspect': aspect.wire});
    return CameraOpenInfo.fromMap(m!);
  }

  Future<void> close() => _invoke<void>('close');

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
