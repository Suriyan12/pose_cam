import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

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
  CameraController(
    this._service, {
    CaptureAspect aspect = CaptureAspect.ratio4x3,
    bool raw = false,
    bool poseAnalysis = false,
  }) : _state = CameraState(aspect: aspect, raw: raw, poseAnalysis: poseAnalysis);

  final CameraService _service;
  CameraState _state;
  StreamSubscription<CameraEvent>? _events;
  bool _disposed = false;
  bool _suspended = false;

  /// Incremented for every open request; results of superseded requests are ignored.
  int _openRequest = 0;

  // Settings updates are coalesced: at most one in flight, later changes merged into the next.
  Map<String, Object?>? _pendingSettings;
  bool _settingsInFlight = false;

  Timer? _countdownTimer;
  final _notices = StreamController<String>.broadcast();

  /// Transient user-facing messages (unsupported setting, resolution fallback...).
  Stream<String> get notices => _notices.stream;

  void _notice(String message) {
    if (!_disposed) _notices.add(message);
  }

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
        _update(
          _state.copyWith(
            status: permission == PermissionStatus.permanentlyDenied
                ? CameraStatus.permissionPermanentlyDenied
                : CameraStatus.permissionDenied,
            error: const CameraError(CameraErrorCode.permissionDenied),
          ),
        );
        return;
      }
      final cameras = await _service.getCameras();
      if (_disposed) return;
      if (cameras.isEmpty) {
        _update(
          _state.copyWith(
            status: CameraStatus.noCamera,
            cameras: cameras,
            error: const CameraError(CameraErrorCode.noCamera),
          ),
        );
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
    // Capture sizes are per camera: a size picked on one lens must not carry over to
    // another (it may be missing from that camera's list, or a tiny size there).
    _update(_state.copyWith(cameraId: cameraId, stillSize: null));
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
    if (aspect == _state.aspect && _state.stillSize == null && _state.status == CameraStatus.ready) return;
    if (_state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(aspect: aspect, stillSize: null));
    if (_state.cameraId != null) await _open();
  }

  /// Chooses an explicit capture resolution from the camera's reported JPEG sizes
  /// (null = largest size of the current aspect).
  Future<void> setStillSize(Size? size) async {
    if (_state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(stillSize: size));
    if (_state.cameraId != null) await _open();
  }

  /// Turns DNG capture on/off (reconfigures the session; ignored if the camera has no RAW).
  Future<void> setRaw(bool enabled) async {
    if (enabled == _state.raw || _state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(raw: enabled));
    if (_state.cameraId != null) await _open();
  }

  /// Adds/removes the pose-analysis stream (reconfigures the session).
  Future<void> setPoseAnalysis(bool enabled) async {
    if (enabled == _state.poseAnalysis || _state.status == CameraStatus.capturing) return;
    _update(_state.copyWith(poseAnalysis: enabled));
    if (_state.cameraId != null) await _open();
  }

  // ------------------------------------------------------------------ pro controls

  Future<void> setZoom(double ratio) => updateSettings({'zoomRatio': ratio});
  Future<void> setEv(int index) => updateSettings({'evIndex': index});

  /// null = automatic ISO.
  Future<void> setIso(int? iso) => updateSettings({'iso': iso});

  /// null = automatic shutter speed.
  Future<void> setShutter(int? exposureNs) => updateSettings({'exposureNs': exposureNs});
  Future<void> setManualFocus(double diopters) => updateSettings({'focusMode': 'manual', 'focusDistance': diopters});
  Future<void> setWhiteBalance(int awbMode) => updateSettings({'awbMode': awbMode, 'kelvin': null});
  Future<void> setKelvin(int kelvin) => updateSettings({'kelvin': kelvin});
  Future<void> setFlash(FlashSetting flash) => updateSettings({'flash': flash.name});
  Future<void> setAeAfLock(bool locked) => updateSettings({'aeAfLock': locked});

  /// Back to continuous autofocus with whole-frame metering.
  Future<void> resetFocus() => _settingsCall(_service.resetFocus);

  /// Focus and meter at a normalized point (0..1) of the upright preview.
  Future<void> focusAt(Offset point) => _settingsCall(() => _service.focusAt(point));

  /// Focus/meter at [point] and lock exposure and focus there.
  Future<void> focusAndLockAt(Offset point) async {
    await focusAt(point);
    await setAeAfLock(true);
  }

  Future<void> _settingsCall(Future<CameraSettings> Function() call) async {
    if (_state.status != CameraStatus.ready) return;
    try {
      final applied = await call();
      _update(_state.copyWith(settings: applied));
    } on CameraError catch (e) {
      _notice(_settingsMessage(e));
    }
  }

  /// Sends a partial settings update. Coalesces rapid changes (slider drags, pinch zoom).
  Future<void> updateSettings(Map<String, Object?> update) async {
    if (_state.status != CameraStatus.ready && _state.status != CameraStatus.capturing) return;
    _pendingSettings = {...?_pendingSettings, ...update};
    if (_settingsInFlight) return;
    _settingsInFlight = true;
    try {
      while (_pendingSettings != null && !_disposed) {
        final next = _pendingSettings!;
        _pendingSettings = null;
        try {
          final applied = await _service.updateSettings(next);
          _update(_state.copyWith(settings: applied));
        } on CameraError catch (e) {
          _notice(_settingsMessage(e));
        }
      }
    } finally {
      _settingsInFlight = false;
    }
  }

  /// Unsupported-setting messages from the engine are written for users; others are mapped.
  String _settingsMessage(CameraError e) =>
      e.code == CameraErrorCode.unsupported && e.details != null ? e.details! : e.userMessage;

  // ------------------------------------------------------------------ self-timer

  /// Counts down [seconds] then captures. Completes with the result, or null if cancelled.
  Future<CaptureResult?> captureWithTimer(int seconds) async {
    if (seconds <= 0) return capture();
    if (!_state.canCapture) throw const CameraError(CameraErrorCode.invalidState, 'not ready');
    final done = Completer<bool>();
    var left = seconds;
    _update(_state.copyWith(countdown: left));
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      left--;
      if (left <= 0) {
        t.cancel();
        _countdownTimer = null;
        _update(_state.copyWith(countdown: null));
        if (!done.isCompleted) done.complete(true);
      } else {
        _update(_state.copyWith(countdown: left));
      }
    });
    _countdownCompleter = done;
    final proceed = await done.future;
    _countdownCompleter = null;
    if (!proceed || _disposed || !_state.canCapture) return null;
    return capture();
  }

  Completer<bool>? _countdownCompleter;

  void cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _update(_state.copyWith(countdown: null));
    final c = _countdownCompleter;
    if (c != null && !c.isCompleted) c.complete(false);
  }

  Future<void> _open() async {
    final cameraId = _state.cameraId;
    if (cameraId == null || _disposed) return;
    final request = ++_openRequest;
    _update(_state.copyWith(status: CameraStatus.opening, error: null));
    try {
      final info = await _service.open(
        cameraId,
        aspect: _state.aspect,
        stillSize: _state.stillSize,
        raw: _state.raw,
        poseAnalysis: _state.poseAnalysis,
      );
      if (request != _openRequest || _disposed) return;
      _update(_state.copyWith(status: CameraStatus.ready, openInfo: info, settings: info.settings, exposure: null));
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
      if (result.rawError != null) _notice('The photo was saved, but its RAW (DNG) file could not be saved.');
      return result;
    } on CameraError catch (e) {
      // Capture failures are transient: the engine restores the preview itself and reports it.
      debugPrint('capture failed: $e');
      rethrow;
    } finally {
      _update(
        _state.copyWith(
          pendingSaves: _state.pendingSaves > 0 ? _state.pendingSaves - 1 : 0,
          // If no state event moved us on (e.g. capture rejected), fall back to ready.
          status: _state.status == CameraStatus.capturing ? CameraStatus.ready : null,
        ),
      );
    }
  }

  // ------------------------------------------------------------------ lifecycle

  /// The camera screen is no longer visible (another route covers it): release the camera.
  Future<void> suspend() async {
    if (_suspended) return;
    cancelCountdown();
    _suspended = true;
    _openRequest++;
    try {
      await _service.close(keepSettings: true);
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
    _countdownTimer?.cancel();
    final c = _countdownCompleter;
    if (c != null && !c.isCompleted) c.complete(false);
    _disposed = true;
    _openRequest++;
    _events?.cancel();
    _notices.close();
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
        _update(
          _state.copyWith(
            status: status,
            openInfo: info ?? _state.openInfo,
            settings: info?.settings,
            error: status == CameraStatus.ready ? null : _state.error,
          ),
        );
      case CameraErrorEvent(:final code, :final message):
        _fail(CameraError(CameraErrorCode.fromWire(code), message));
      case CameraOrientationEvent(:final degrees):
        _update(_state.copyWith(deviceOrientation: degrees));
      case ExposureEvent(:final exposure):
        _update(_state.copyWith(exposure: exposure));
      case CameraWarningEvent(:final message):
        _notice(message);
      case PoseEvent():
        break; // handled by PoseController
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
