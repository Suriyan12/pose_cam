import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_controller.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_state.dart';

import 'fakes/fake_camera_service.dart';

void main() {
  late FakeCameraService service;
  late CameraController controller;
  var disposed = false;

  setUp(() {
    service = FakeCameraService();
    controller = CameraController(service);
    disposed = false;
  });

  tearDown(() {
    if (!disposed) controller.dispose();
  });

  group('initialize', () {
    test('opens the first back camera and becomes ready', () async {
      await controller.initialize();
      expect(controller.state.status, CameraStatus.ready);
      expect(controller.state.cameraId, '0');
      expect(controller.state.openInfo?.stillSize.width, 4080);
      expect(service.calls, containsAllInOrder(['checkPermission', 'getCameras', 'open:0:4:3']));
      expect(service.calls, isNot(contains('requestPermission')));
    });

    test('requests permission when not granted; denial is reported and retry recovers', () async {
      service
        ..permission = PermissionStatus.denied
        ..requestResult = PermissionStatus.denied;
      await controller.initialize();
      expect(controller.state.status, CameraStatus.permissionDenied);
      expect(service.calls, contains('requestPermission'));
      expect(service.calls.where((c) => c.startsWith('open')), isEmpty);

      service.requestResult = PermissionStatus.granted;
      await controller.retry();
      expect(controller.state.status, CameraStatus.ready);
    });

    test('permanent denial is distinguished', () async {
      service
        ..permission = PermissionStatus.denied
        ..requestResult = PermissionStatus.permanentlyDenied;
      await controller.initialize();
      expect(controller.state.status, CameraStatus.permissionPermanentlyDenied);
      await controller.openAppSettings();
      expect(service.calls.last, 'openAppSettings');
    });

    test('no cameras', () async {
      service.cameras = [];
      await controller.initialize();
      expect(controller.state.status, CameraStatus.noCamera);
      expect(controller.state.error?.code, CameraErrorCode.noCamera);
    });

    test('open failure shows the error and retry reopens', () async {
      service.openError = const CameraError(CameraErrorCode.cameraInUse, 'busy');
      await controller.initialize();
      expect(controller.state.status, CameraStatus.error);
      expect(controller.state.error?.code, CameraErrorCode.cameraInUse);

      await controller.retry();
      expect(controller.state.status, CameraStatus.ready);
      expect(controller.state.error, isNull);
    });
  });

  group('reconfiguration', () {
    setUp(() => controller.initialize());

    test('switchFacing toggles between back and front', () async {
      await controller.switchFacing();
      expect(controller.state.cameraId, '1');
      expect(controller.state.openInfo?.facing, CameraFacing.front);
      await controller.switchFacing();
      expect(controller.state.cameraId, '0');
    });

    test('setAspect reopens with the new aspect', () async {
      await controller.setAspect(CaptureAspect.ratio16x9);
      expect(service.calls.last, 'open:0:16:9');
      expect(controller.state.aspect, CaptureAspect.ratio16x9);
      expect(controller.state.openInfo?.stillSize.height, 2296);
    });

    test('a superseded open that fails does not surface an error', () async {
      final gate = Completer<void>();
      service
        ..openGate = gate
        ..openError = const CameraError(CameraErrorCode.invalidState, 'closed before open finished');
      final first = controller.selectCamera('1');
      final second = controller.selectCamera('0');
      service.openGate = null;
      gate.complete();
      await Future.wait([first, second]);
      expect(controller.state.status, CameraStatus.ready);
      expect(controller.state.cameraId, '0');
      expect(controller.state.error, isNull);
    });

    test('unknown camera id is ignored', () async {
      await controller.selectCamera('99');
      expect(controller.state.cameraId, '0');
    });
  });

  group('capture', () {
    setUp(() => controller.initialize());

    test('is ready again before saving completes; result recorded after save', () async {
      final save = Completer<void>();
      service.saveGate = save;
      final future = controller.capture();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, CameraStatus.ready, reason: 'native returned to previewing');
      expect(controller.state.pendingSaves, 1);
      expect(controller.state.canCapture, isTrue);

      save.complete();
      final result = await future;
      expect(result.width, 4080);
      expect(controller.state.pendingSaves, 0);
      expect(controller.state.lastCapture?.uri, result.uri);
    });

    test('two quick captures both save', () async {
      final save = Completer<void>();
      service.saveGate = save;
      final a = controller.capture();
      await Future<void>.delayed(Duration.zero);
      final b = controller.capture();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.pendingSaves, 2);
      save.complete();
      final results = await Future.wait([a, b]);
      expect(results.map((r) => r.displayName).toSet(), hasLength(2));
      expect(controller.state.pendingSaves, 0);
    });

    test('failure is thrown and the camera stays usable', () async {
      service.captureError = const CameraError(CameraErrorCode.captureFailed, 'boom');
      await expectLater(controller.capture(), throwsA(isA<CameraError>()));
      expect(controller.state.status, CameraStatus.ready);
      expect(controller.state.pendingSaves, 0);
    });

    test('not allowed unless ready', () async {
      await controller.suspend();
      await expectLater(controller.capture(), throwsA(isA<CameraError>()));
      expect(service.calls.where((c) => c == 'capture'), isEmpty);
    });
  });

  group('lifecycle', () {
    setUp(() => controller.initialize());

    test('suspend closes the camera and ignores stale events; resume reopens', () async {
      await controller.suspend();
      expect(service.calls.last, 'close');
      expect(service.keptSettingsOnClose, isTrue, reason: 'covered screen keeps manual settings');
      expect(controller.state.status, CameraStatus.closed);

      service.emit(CameraStateEvent('previewing', FakeCameraService.openInfo('0', CaptureAspect.ratio4x3)));
      expect(controller.state.status, CameraStatus.closed);

      await controller.resume();
      expect(service.calls.last, 'open:0:4:3');
      expect(controller.state.status, CameraStatus.ready);
    });

    test('native background close and reopen are reflected', () async {
      service.emit(const CameraStateEvent('closed', null));
      expect(controller.state.status, CameraStatus.closed);
      service.emit(const CameraStateEvent('opening', null));
      expect(controller.state.status, CameraStatus.opening);
      service.emit(CameraStateEvent('previewing', FakeCameraService.openInfo('0', CaptureAspect.ratio4x3)));
      expect(controller.state.status, CameraStatus.ready);
    });

    test('native error event shows error; a later successful reopen clears it', () async {
      service.emit(const CameraErrorEvent('disconnected', 'taken by another app'));
      expect(controller.state.status, CameraStatus.error);
      expect(controller.state.error?.code, CameraErrorCode.disconnected);
      service.emit(const CameraStateEvent('closed', null));
      expect(controller.state.status, CameraStatus.error, reason: 'error is not hidden by closed');
      service.emit(CameraStateEvent('previewing', FakeCameraService.openInfo('0', CaptureAspect.ratio4x3)));
      expect(controller.state.status, CameraStatus.ready);
      expect(controller.state.error, isNull);
    });

    test('orientation events update device orientation', () {
      service.emit(const CameraOrientationEvent(90));
      expect(controller.state.deviceOrientation, 90);
    });

    test('dispose releases the camera', () {
      controller.dispose();
      disposed = true;
      expect(service.calls.last, 'close');
      expect(service.keptSettingsOnClose, isFalse, reason: 'leaving the screen resets settings');
    });
  });
}
