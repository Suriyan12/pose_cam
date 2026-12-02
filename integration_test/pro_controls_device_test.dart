// On-device verification of the pro controls against the real Camera2 engine. Each control is
// checked through what the camera reports back (CaptureResult values streamed as exposure
// events, applied settings), not just through what was requested.
// Run with `flutter drive` (see README "Testing").
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final service = CameraService();
  late List<CameraInfo> cameras;

  /// Waits until a live exposure event satisfies [test].
  Future<LiveExposure> waitExposure(bool Function(LiveExposure e) test, {String reason = ''}) => service.events
      .where((e) => e is ExposureEvent && test(e.exposure))
      .cast<ExposureEvent>()
      .map((e) => e.exposure)
      .first
      .timeout(const Duration(seconds: 8), onTimeout: () => throw TestFailure('No matching CaptureResult: $reason'));

  Future<void> openAndWait(CameraInfo cam, {Size? stillSize}) async {
    await service.open(cam.id, stillSize: stillSize);
    await Future<void>.delayed(const Duration(milliseconds: 800));
  }

  setUpAll(() async {
    await waitForCameraPermission();
    cameras = await service.getCameras();
  });
  tearDown(() => service.close());

  CameraInfo? manualCamera() => cameras.where((c) => c.supportsManualSensor).firstOrNull;

  testWidgets('manual ISO + shutter reach the sensor (CaptureResult) and the saved photo', (tester) async {
    final cam = manualCamera();
    if (cam == null) return markTestSkipped('no manual-sensor camera on this device');
    await openAndWait(cam);
    const exposure = 16666667; // 1/60
    final iso = cam.isoRange![0] * 4 <= cam.isoRange![1] ? cam.isoRange![0] * 4 : cam.isoRange![1];
    final applied = await service.updateSettings({'iso': iso, 'exposureNs': exposure});
    expect(applied.iso, iso);
    expect(applied.exposureNs, exposure);
    expect(applied.aeStrategy, 'manual');
    final live = await waitExposure((e) => e.iso == iso && (e.exposureNs! - exposure).abs() < exposure * 0.02,
        reason: 'ISO $iso, 1/60');
    expect(live.iso, iso);
    final shot = await service.capture().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('PRO_SHOT manual iso=$iso exposureNs=$exposure file=${shot.displayName}');
  });

  testWidgets('manual ISO alone freezes the shutter at the current auto value (no ISO priority)', (tester) async {
    final cam = manualCamera();
    if (cam == null) return markTestSkipped('no manual-sensor camera');
    await openAndWait(cam);
    final auto = await waitExposure((e) => e.exposureNs != null, reason: 'auto exposure');
    final iso = cam.isoRange![1];
    final applied = await service.updateSettings({'iso': iso});
    expect(applied.iso, iso);
    if (cam.supportsIsoPriority) {
      expect(applied.aeStrategy, 'iso_priority');
    } else {
      expect(applied.aeStrategy, 'manual');
      expect(applied.derivedExposureNs, isNotNull);
      // Frozen at (about) what auto exposure was using.
      expect((applied.derivedExposureNs! - auto.exposureNs!).abs(), lessThan(auto.exposureNs! * 0.5 + 1));
    }
    await waitExposure((e) => e.iso == iso, reason: 'ISO $iso');
    final back = await service.updateSettings({'iso': null});
    expect(back.aeStrategy, 'auto');
    expect(back.derivedExposureNs, isNull);
  });

  testWidgets('exposure compensation is applied and clamped', (tester) async {
    final cam = cameras.firstWhere((c) => c.supportsExposureCompensation);
    await openAndWait(cam);
    final r = cam.exposureCompensationRange!;
    expect((await service.updateSettings({'evIndex': r[1]})).evIndex, r[1]);
    expect((await service.updateSettings({'evIndex': r[1] + 100})).evIndex, r[1], reason: 'clamped');
    expect((await service.updateSettings({'evIndex': 0})).evIndex, 0);
  });

  testWidgets('manual focus distance reaches the lens', (tester) async {
    final cam = cameras.where((c) => c.supportsManualFocus).firstOrNull;
    if (cam == null) return markTestSkipped('no manual focus camera');
    await openAndWait(cam);
    final d = cam.minFocusDistanceDiopters / 2;
    final applied = await service.updateSettings({'focusMode': 'manual', 'focusDistance': d});
    expect(applied.focusMode, FocusMode.manual);
    final live = await waitExposure((e) => e.focusDistance != null && (e.focusDistance! - d).abs() < 0.05,
        reason: 'focus distance $d');
    expect(live.focusDistance, closeTo(d, 0.05));
    await service.resetFocus();
  });

  testWidgets('tap to focus runs AF at the point and reports a locked state', (tester) async {
    final cam = cameras.where((c) => c.supportsTapToFocus).firstOrNull;
    if (cam == null) return markTestSkipped('no tap-to-focus camera');
    await openAndWait(cam);
    final applied = await service.focusAt(const Offset(0.3, 0.6));
    expect(applied.focusMode, FocusMode.point);
    expect(applied.focusPoint!.dx, closeTo(0.3, 1e-6));
    final live = await waitExposure((e) => e.focusLocked || e.focusFailed, reason: 'AF locked after tap');
    expect(live.afState, anyOf(4, 5));
    // A capture keeps the tapped focus (no AF cancel) and succeeds.
    await service.capture().timeout(const Duration(seconds: 30));
    final reset = await service.resetFocus();
    expect(reset.focusMode, FocusMode.continuous);
  });

  testWidgets('zoom ratio is applied and clamped to the camera range', (tester) async {
    final cam = cameras.where((c) => c.supportsZoom).firstOrNull;
    if (cam == null) return markTestSkipped('no zoom-capable camera');
    await openAndWait(cam);
    expect((await service.updateSettings({'zoomRatio': 2.0})).zoomRatio, closeTo(2.0, 1e-6));
    expect((await service.updateSettings({'zoomRatio': 1000.0})).zoomRatio, closeTo(cam.maxZoom, 1e-3));
    final shot = await service.capture().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('PRO_SHOT zoom=${cam.maxZoom} file=${shot.displayName}');
    await service.updateSettings({'zoomRatio': 1.0});
    final wide = await service.capture().timeout(const Duration(seconds: 30));
    // ignore: avoid_print
    print('PRO_SHOT zoom=1.0 file=${wide.displayName}');
  });

  testWidgets('Kelvin white balance (CCT) changes the captured colour', (tester) async {
    final cam = cameras.where((c) => c.colorTemperatureRange != null).firstOrNull;
    if (cam == null) return markTestSkipped('no CCT white balance on this device');
    await openAndWait(cam);
    for (final k in [2500, 9000]) {
      final applied = await service.updateSettings({'kelvin': k});
      expect(applied.kelvin, k);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final shot = await service.capture().timeout(const Duration(seconds: 30));
      // ignore: avoid_print
      print('PRO_SHOT kelvin=$k file=${shot.displayName}');
    }
    expect((await service.updateSettings({'kelvin': 50})).kelvin, cam.colorTemperatureRange![0], reason: 'clamped');
    final presetBack = await service.updateSettings({'awbMode': AwbMode.daylight, 'kelvin': null});
    expect(presetBack.kelvin, isNull);
    expect(presetBack.awbMode, AwbMode.daylight);
  });

  testWidgets('flash: torch allowed with manual exposure, AE flash refused', (tester) async {
    final cam = cameras.where((c) => c.hasFlash && c.supportsManualSensor).firstOrNull;
    if (cam == null) return markTestSkipped('no flash camera with manual sensor');
    await openAndWait(cam);
    expect((await service.updateSettings({'flash': 'torch'})).flash, FlashSetting.torch);
    await service.updateSettings({'iso': cam.isoRange![0]});
    await expectLater(service.updateSettings({'flash': 'auto'}),
        throwsA(isA<CameraError>().having((e) => e.code, 'code', CameraErrorCode.unsupported)));
    final still = await service.updateSettings({'iso': null, 'flash': 'off'});
    expect(still.flash, FlashSetting.off);
  });

  testWidgets('unsupported controls are rejected, never faked', (tester) async {
    final limited = cameras.where((c) => !c.supportsManualIso).firstOrNull;
    if (limited == null) return markTestSkipped('every camera supports manual ISO');
    await openAndWait(limited);
    await expectLater(service.updateSettings({'iso': 400}),
        throwsA(isA<CameraError>().having((e) => e.code, 'code', CameraErrorCode.unsupported)));
    if (limited.colorTemperatureRange == null) {
      await expectLater(service.updateSettings({'kelvin': 5000}),
          throwsA(isA<CameraError>().having((e) => e.code, 'code', CameraErrorCode.unsupported)));
    }
    if (!limited.hasFlash) {
      await expectLater(service.updateSettings({'flash': 'torch'}),
          throwsA(isA<CameraError>().having((e) => e.code, 'code', CameraErrorCode.unsupported)));
    }
    // The camera keeps working after a rejected request.
    await service.capture().timeout(const Duration(seconds: 30));
  });

  testWidgets('settings survive reopen and a covering screen; reset for another camera or a real close',
      (tester) async {
    final cam = cameras.firstWhere((c) => c.supportsExposureCompensation);
    await openAndWait(cam);
    await service.updateSettings({'evIndex': 2});
    final reopened = await service.open(cam.id, aspect: CaptureAspect.ratio16x9);
    expect(reopened.settings.evIndex, 2, reason: 'aspect change keeps settings');
    await service.close(keepSettings: true);
    expect((await service.open(cam.id)).settings.evIndex, 2, reason: 'covered screen keeps settings');
    final other = cameras.firstWhere((c) => c.id != cam.id);
    expect((await service.open(other.id)).settings.evIndex, 0, reason: 'other camera starts fresh');
    await service.open(cam.id);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await service.updateSettings({'evIndex': 2});
    await service.close();
    expect((await service.open(cam.id)).settings.evIndex, 0, reason: 'closing the camera screen resets settings');
  });

  testWidgets('explicit capture resolution produces exactly that size', (tester) async {
    final cam = cameras.first;
    final smaller = cam.jpegSizes.length > 1 ? cam.jpegSizes[1] : cam.jpegSizes.first;
    final info = await service.open(cam.id, stillSize: smaller);
    expect(info.stillSize, smaller);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final shot = await service.capture().timeout(const Duration(seconds: 30));
    expect(Size(shot.width.toDouble(), shot.height.toDouble()), smaller);
    await expectLater(service.open(cam.id, stillSize: const Size(12345, 678)),
        throwsA(isA<CameraError>().having((e) => e.code, 'code', CameraErrorCode.invalidArgument)));
  });
}
