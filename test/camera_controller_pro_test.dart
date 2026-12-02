import 'dart:async';
import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_controller.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_state.dart';

import 'fakes/fake_camera_service.dart';

void main() {
  late FakeCameraService service;
  late CameraController controller;

  setUp(() async {
    service = FakeCameraService();
    controller = CameraController(service);
    await controller.initialize();
  });
  tearDown(() => controller.dispose());

  test('settings come back from the engine as applied', () async {
    await controller.setIso(800);
    expect(controller.state.settings.iso, 800);
    expect(controller.state.settings.derivedExposureNs, isNotNull, reason: 'fake freezes shutter like the engine');
    await controller.setIso(null);
    expect(controller.state.settings.iso, isNull);
  });

  test('rapid updates are coalesced: one in flight, the rest merged into one follow-up', () async {
    final gate = Completer<void>();
    service.settingsGate = gate;
    final first = controller.setZoom(1.5);
    await Future<void>.delayed(Duration.zero);
    unawaited(controller.setZoom(2.0));
    unawaited(controller.setZoom(2.5));
    unawaited(controller.setEv(3));
    service.settingsGate = null;
    gate.complete();
    await first;
    await Future<void>.delayed(Duration.zero);
    expect(service.settingsUpdates, hasLength(2));
    expect(service.settingsUpdates.last, {'zoomRatio': 2.5, 'evIndex': 3});
    expect(controller.state.settings.zoomRatio, 2.5);
    expect(controller.state.settings.evIndex, 3);
  });

  test('unsupported settings produce a user notice and change nothing', () async {
    service.unsupportedKeys = {'iso'};
    final notices = <String>[];
    final sub = controller.notices.listen(notices.add);
    await controller.setIso(400);
    await Future<void>.delayed(Duration.zero);
    expect(notices.single, contains('not supported'));
    expect(controller.state.settings.iso, isNull);
    await sub.cancel();
  });

  test('tap focus, lock and reset', () async {
    await controller.focusAt(const Offset(0.25, 0.75));
    expect(controller.state.settings.focusMode, FocusMode.point);
    expect(controller.state.settings.focusPoint, const Offset(0.25, 0.75));
    await controller.focusAndLockAt(const Offset(0.5, 0.5));
    expect(controller.state.settings.aeAfLock, isTrue);
    await controller.resetFocus();
    expect(controller.state.settings.focusMode, FocusMode.continuous);
    expect(controller.state.settings.aeAfLock, isFalse);
  });

  test('switching camera takes the new camera\'s settings (engine resets them)', () async {
    await controller.setIso(800);
    await controller.switchFacing();
    expect(controller.state.settings.iso, isNull);
  });

  test('explicit resolution is passed to the engine; aspect change clears it', () async {
    await controller.setStillSize(const Size(8160, 6120));
    expect(service.calls.last, 'open:0:4:3:8160x6120');
    expect(controller.state.openInfo!.stillSize, const Size(8160, 6120));
    await controller.setAspect(CaptureAspect.ratio16x9);
    expect(service.calls.last, 'open:0:16:9');
    expect(controller.state.stillSize, isNull);
  });

  test('live exposure and warnings from native events', () async {
    final notices = <String>[];
    final sub = controller.notices.listen(notices.add);
    service.emit(const ExposureEvent(LiveExposure(iso: 320, exposureNs: 8000000, afState: 4)));
    expect(controller.state.exposure!.iso, 320);
    expect(controller.state.exposure!.focusLocked, isTrue);
    service.emit(const CameraWarningEvent('resolutionFallback', '8160x6120 is not supported; using 4080x3060.'));
    await Future<void>.delayed(Duration.zero);
    expect(notices.single, contains('using 4080x3060'));
    await sub.cancel();
  });

  test('self-timer counts down then captures; capture disabled meanwhile', () {
    fakeAsync((async) {
      final c = CameraController(service);
      c.initialize();
      async.flushMicrotasks();
      CaptureResult? result;
      c.captureWithTimer(3).then((r) => result = r);
      async.flushMicrotasks();
      expect(c.state.countdown, 3);
      expect(c.state.canCapture, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(c.state.countdown, 2);
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(c.state.countdown, isNull);
      expect(result, isNotNull);
      expect(service.calls.where((x) => x == 'capture'), hasLength(1));
      c.dispose();
    });
  });

  test('cancelled countdown does not capture', () {
    fakeAsync((async) {
      final c = CameraController(service);
      c.initialize();
      async.flushMicrotasks();
      var completed = false;
      CaptureResult? result;
      c.captureWithTimer(10).then((r) {
        completed = true;
        result = r;
      });
      async.elapse(const Duration(seconds: 2));
      c.cancelCountdown();
      async.flushMicrotasks();
      expect(completed, isTrue);
      expect(result, isNull);
      expect(c.state.countdown, isNull);
      async.elapse(const Duration(seconds: 10));
      expect(service.calls.where((x) => x == 'capture'), isEmpty);
      c.dispose();
    });
  });

  test('settings are not sent while the camera is not ready', () async {
    await controller.suspend();
    await controller.setZoom(3);
    expect(service.settingsUpdates, isEmpty);
    expect(controller.state.status, CameraStatus.closed);
  });

  test('timer refuses to start when not ready', () async {
    await controller.suspend();
    expect(() => controller.captureWithTimer(3), throwsA(isA<CameraError>()));
  });
}
