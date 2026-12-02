// On-device test of the native Camera2 engine through the real platform channels.
// Requires a device/emulator with a camera and the CAMERA permission already granted
// (see README "Testing"); runtime permission dialogs cannot be answered from Flutter.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final service = CameraService();

  Future<CameraStateEvent> nextState(String state) => service.events
      .where((e) => e is CameraStateEvent && e.state == state)
      .cast<CameraStateEvent>()
      .first
      .timeout(const Duration(seconds: 20));

  setUpAll(() async {
    expect(await service.checkPermission(), PermissionStatus.granted,
        reason: 'Grant CAMERA first: adb shell pm grant com.posecam.app android.permission.CAMERA');
  });

  tearDown(() => service.close());

  testWidgets('enumerates cameras with real capabilities', (tester) async {
    final cameras = await service.getCameras();
    expect(cameras, isNotEmpty);
    for (final c in cameras) {
      expect(c.jpegSizes, isNotEmpty, reason: 'camera ${c.id} has no JPEG sizes');
      expect(c.previewSizes, isNotEmpty, reason: 'camera ${c.id} has no preview sizes');
      expect([0, 90, 180, 270], contains(c.sensorOrientation));
    }
  });

  testWidgets('every camera opens, previews and captures a full-size still', (tester) async {
    final cameras = await service.getCameras();
    for (final camera in cameras) {
      final info = await service.open(camera.id);
      expect(info.cameraId, camera.id);
      expect(info.textureId, greaterThanOrEqualTo(0));

      // The still output must be the largest 4:3 JPEG size the camera reports (no downscaling).
      final fourThree = camera.jpegSizes.where((s) => ((s.width / s.height) - 4 / 3).abs() < 0.02).toList();
      final expected = (fourThree.isEmpty ? camera.jpegSizes : fourThree)
          .reduce((a, b) => a.width * a.height >= b.width * b.height ? a : b);
      expect(info.stillSize, expected);

      final result = await service.capture().timeout(const Duration(seconds: 30));
      expect(result.width, info.stillSize.width.toInt(), reason: 'camera ${camera.id}');
      expect(result.height, info.stillSize.height.toInt(), reason: 'camera ${camera.id}');
      expect(result.sizeBytes, greaterThan(0));
      expect(result.uri, startsWith('content://media/'));
      expect(result.displayName, matches(RegExp(r'^PoseCam_\d{8}_\d{6}(_\d+)?\.jpg$')));
      // EXIF orientation must be present and consistent with the requested JPEG_ORIENTATION
      // (or 1 if the HAL rotated pixels instead).
      const exifFor = {0: 1, 90: 6, 180: 3, 270: 8};
      expect([exifFor[result.jpegOrientation], 1], contains(result.exifOrientation));
    }
  });

  testWidgets('each capture aspect produces a matching still size', (tester) async {
    final cameras = await service.getCameras();
    final back = cameras.firstWhere((c) => c.facing == CameraFacing.back, orElse: () => cameras.first);
    for (final aspect in [CaptureAspect.ratio4x3, CaptureAspect.ratio16x9, CaptureAspect.ratio1x1]) {
      final ratio = switch (aspect) {
        CaptureAspect.ratio4x3 => 4 / 3,
        CaptureAspect.ratio16x9 => 16 / 9,
        _ => 1.0,
      };
      final info = await service.open(back.id, aspect: aspect);
      final offered = back.jpegSizes.any((s) => ((s.width / s.height) - ratio).abs() < 0.02);
      if (offered) {
        expect(info.stillSize.width / info.stillSize.height, closeTo(ratio, 0.02), reason: aspect.wire);
        // Preview must have the same aspect so the overlay matches the captured field of view.
        expect(info.previewSize.width / info.previewSize.height, closeTo(ratio, 0.02), reason: aspect.wire);
      }
    }
  });

  testWidgets('second capture while one is in flight is rejected, not crashed', (tester) async {
    final cameras = await service.getCameras();
    await service.open(cameras.first.id);
    final first = service.capture();
    await expectLater(service.capture(), throwsA(anything));
    final ok = await first.timeout(const Duration(seconds: 30));
    expect(ok.sizeBytes, greaterThan(0));
  });

  testWidgets('close releases the camera and emits closed', (tester) async {
    final cameras = await service.getCameras();
    await service.open(cameras.first.id);
    final closed = nextState('closed');
    await service.close();
    await closed;
    await expectLater(service.capture(), throwsA(anything));
  });
}
