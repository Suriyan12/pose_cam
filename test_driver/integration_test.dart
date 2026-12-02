// Host-side driver for `flutter drive`. Grants the CAMERA runtime permission over adb (tests
// cannot answer the system dialog), then runs the on-device integration test.
//
// Uses $ADB if set (otherwise `adb` on PATH) and $ANDROID_SERIAL to pick the device.
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() async {
  final adb = Platform.environment['ADB'] ?? 'adb';
  final serial = Platform.environment['ANDROID_SERIAL'];
  final result = await Process.run(adb, [
    if (serial != null) ...['-s', serial],
    'shell', 'pm', 'grant', 'com.posecam.app', 'android.permission.CAMERA',
  ]);
  if (result.exitCode != 0) {
    stderr.writeln('Could not grant CAMERA permission via $adb: ${result.stderr}');
  }
  await integrationDriver();
}
