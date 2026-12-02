import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';

/// The host driver (test_driver/integration_test.dart) grants CAMERA over adb right after the
/// app starts; wait for it rather than racing it.
Future<void> waitForCameraPermission({Duration timeout = const Duration(seconds: 20)}) async {
  final service = CameraService();
  final end = DateTime.now().add(timeout);
  while (await service.checkPermission() != PermissionStatus.granted) {
    if (DateTime.now().isAfter(end)) {
      fail('CAMERA permission not granted. Run via `flutter drive` with test_driver/integration_test.dart '
          '(see README "Testing").');
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}
