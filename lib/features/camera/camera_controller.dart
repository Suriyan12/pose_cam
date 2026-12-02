import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/errors/camera_error.dart';
import 'camera_models.dart';
import 'camera_service.dart';
import 'camera_state.dart';

/// Owns the camera screen's state and talks to the native engine through [CameraService].
///
/// App backgrounding / screen lock are handled natively (the engine closes and reopens the
/// camera itself and reports it through state events). This controller additionally closes the
/// camera when the camera screen is covered by another route ([suspend]/[resume]) and when it
/// is disposed.
class CameraController extends ChangeNotifier {
  CameraController(this._service, {CaptureAspect aspect = CaptureAspect.ratio4x3})
      : _state = CameraState(aspect: aspect);

  final CameraService _service;
  CameraState _state;
  StreamSubscription<CameraEvent>? _events;
  bool _disposed = false;
  bool _suspended = false;

  /// Incremented for every open request; results of superseded requests are ignored.
  int _openRequest = 0;

  CameraState get state => _state;

  void _update(CameraState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  // ------------------------------------------------------------------ setup

  Future<void> initialize() async {
    _events ??= _service.events.listen(_onEvent, onError: (Object e) => debugPrint('camera event error: $e'));
    _update(_state.copyWith(status: CameraStatus.initializing, error: null));
    try {
      var permission = await _service.checkPermission();
      if (permission != PermissionStatus.granted) permission = await _service.requestPermission();
      if (_disposed) return;
      if (permission != PermissionStatus.granted) {
        _update(_state.copyWith(
          status: permission == PermissionStatus.permanentlyDenied
              ? CameraStatus.permissionPermanentlyDenied
              : CameraStatus.permissionDenied,
          error: const CameraError(CameraErrorCode.permissionDenied),
        ));
        return;
      }
      final cameras = await _service.getCameras();
      if (_disposed) return;
      if (cameras.isEmpty) {
        _update(_state.copyWith(status: CameraStatus.noCamera, cameras: cameras, error: const CameraError(CameraErrorCode.noCamera)));
        return;
      }
      final initial = cameras.firstWhere((c) => c.facing == CameraFacing.back, orElse: () => cameras.first);
      _update(_state.copyWith(cameras: cameras, cameraId: initial.id));
      if (!_suspended) await _open();
    } on CameraError catch (e) {
      _fail(e);
    }
  }

  /// Recovers from an error or permission denial.
  Future<void> retry() {
    if (_state.cameras.isEmpty || _state.cameraId == null) return initialize();
    return _open();
  }

  Future<void> openAppSettings() => _service.openAppSettings();

  // ------------------------------------------------------------------ camera selection

  Future<void> selectCamera(String cameraId) async {
    if (cameraId == _state.cameraId && _state.status == CameraStatus.ready) return;
    if (!_state.cameras.any((c) => c.id == cameraId)) return;
    if (_state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(cameraId: cameraId));
    await _open();
  }

  /// Switches between front and back (the first camera of the other facing).
  Future<void> switchFacing() async {
    final current = _state.selectedCamera;
    if (current == null) return;
    final wantFront = current.facing != CameraFacing.front;
    final target = _state.cameras.where((c) => (c.facing == CameraFacing.front) == wantFront).firstOrNull;
    if (target != null) await selectCamera(target.id);
  }

  Future<void> setAspect(CaptureAspect aspect) async {
    if (aspect == _state.aspect && _state.status == CameraStatus.ready) return;
    if (_state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(aspect: aspect));
    if (_state.cameraId != null) await _open();
  }

  Future<void> _open() async {
    final cameraId = _state.cameraId;
    if (cameraId == null || _disposed) return;
    final request = ++_openRequest;
    _update(_state.copyWith(status: CameraStatus.opening, error: null));
    try {
      final info = await _service.open(cameraId, aspect: _state.aspect);
      if (request != _openRequest || _disposed) return;
      _update(_state.copyWith(status: CameraStatus.ready, openInfo: info));
    } on CameraError catch (e) {
      // A newer open (rapid switching) cancels older ones natively; that is not an error.
      if (request != _openRequest) return;
      _fail(e);
    }
  }

  // ------------------------------------------------------------------ capture

  /// Captures a still. Completes when the photo is saved; throws [CameraError] on failure.
  /// The camera becomes ready for the next shot as soon as the image is captured, before
  /// saving finishes.
  Future<CaptureResult> capture() async {
    if (!_state.canCapture) throw const CameraError(CameraErrorCode.invalidState, 'not ready');
    _update(_state.copyWith(status: CameraStatus.capturing, pendingSaves: _state.pendingSaves + 1));
    try {
      final result = await _service.capture();
      _update(_state.copyWith(lastCapture: result));
      return result;
    } on CameraError catch (e) {
      // Capture failures are transient: the engine restores the preview itself and reports it.
      debugPrint('capture failed: $e');
      rethrow;
    } finally {
      _update(_state.copyWith(
        pendingSaves: _state.pendingSaves > 0 ? _state.pendingSaves - 1 : 0,
        // If no state event moved us on (e.g. capture rejected), fall back to ready.
        status: _state.status == CameraStatus.capturing ? CameraStatus.ready : null,
      ));
    }
  }

  // ------------------------------------------------------------------ lifecycle

  /// The camera screen is no longer visible (another route covers it): release the camera.
  Future<void> suspend() async {
    if (_suspended) return;
    _suspended = true;
    _openRequest++;
    try {
      await _service.close();
    } on CameraError catch (e) {
      debugPrint('close on suspend failed: $e');
    }
    _update(_state.copyWith(status: CameraStatus.closed));
  }

  /// The camera screen is visible again.
  Future<void> resume() async {
    if (!_suspended) return;
    _suspended = false;
    if (_state.cameraId == null) return initialize();
    await _open();
  }

  @override
  void dispose() {
    _disposed = true;
    _openRequest++;
    _events?.cancel();
    _service.close().catchError((Object e) => debugPrint('close on dispose failed: $e'));
    super.dispose();
  }

  // ------------------------------------------------------------------ native events

  void _onEvent(CameraEvent event) {
    switch (event) {
      case CameraStateEvent(:final state, :final info):
        final status = switch (state) {
          'opening' => CameraStatus.opening,
          'previewing' => CameraStatus.ready,
          'capturing' => CameraStatus.capturing,
          'error' => CameraStatus.error,
          _ => CameraStatus.closed,
        };
        // While suspended the camera is closed on purpose; ignore stale transitions.
        if (_suspended && status != CameraStatus.closed) return;
        // Keep a specific error visible rather than replacing it with a bare "closed".
        if (_state.status == CameraStatus.error && status == CameraStatus.closed) return;
        _update(_state.copyWith(
          status: status,
          openInfo: info ?? _state.openInfo,
          error: status == CameraStatus.ready ? null : _state.error,
        ));
      case CameraErrorEvent(:final code, :final message):
        _fail(CameraError(CameraErrorCode.fromWire(code), message));
      case CameraOrientationEvent(:final degrees):
        _update(_state.copyWith(deviceOrientation: degrees));
      case CaptureStartedEvent():
      case CaptureCompletedEvent():
        break;
    }
  }

  void _fail(CameraError e) {
    debugPrint('camera error: $e');
    _update(_state.copyWith(status: CameraStatus.error, error: e));
  }
}
