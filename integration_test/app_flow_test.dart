// End-to-end UI flow on a real device/emulator: home → camera → capture → save confirmation,
// camera switching, aspect change, and camera release when covered / closed.
// Run with `flutter drive` (see README "Testing"): the host driver grants CAMERA over adb.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/camera/camera_service.dart';
import 'package:posecam/features/camera/widgets/capture_button.dart';
import 'package:posecam/main.dart';

import 'support.dart';

Future<void> pumpUntil(WidgetTester tester, bool Function() condition,
    {Duration timeout = const Duration(seconds: 30), String? reason}) async {
  final end = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(end)) fail('Timed out waiting for ${reason ?? 'condition'}');
    await tester.pump(const Duration(milliseconds: 100));
  }
}

bool captureEnabled(WidgetTester tester) {
  final f = find.byKey(const Key('captureButton'));
  return f.evaluate().isNotEmpty && tester.widget<CaptureButton>(f).enabled;
}

/// Asks the native engine for a capture directly: it only succeeds if a camera is open.
Future<bool> nativeCameraOpen() async {
  try {
    await CameraService().capture();
    return true;
  } on CameraError catch (e) {
    return e.code != CameraErrorCode.invalidState;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(waitForCameraPermission);

  testWidgets('home → camera → capture → saved; switch; aspect; release', (tester) async {
    await tester.pumpWidget(const PoseCamApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('openCamera')));
    await pumpUntil(tester, () => captureEnabled(tester), reason: 'camera ready');
    expect(find.byType(Texture), findsOneWidget);
    final outputText = tester.widget<Text>(find.byKey(const Key('outputSize'))).data!;
    expect(outputText, matches(RegExp(r'^\d+ × \d+$')));

    // Capture through the UI and wait for the gallery save confirmation.
    await tester.tap(find.byKey(const Key('captureButton')));
    await pumpUntil(tester, () => find.textContaining('Saved to Pictures/PoseCam').evaluate().isNotEmpty,
        reason: 'saved snackbar');
    final saved = tester.widget<Text>(find.textContaining('Saved to Pictures/PoseCam')).data!;
    // The saved size is the configured output size (orientation-agnostic comparison).
    final dims = RegExp(r'(\d+)×(\d+)').firstMatch(saved)!;
    final out = RegExp(r'(\d+) × (\d+)').firstMatch(outputText)!;
    expect({dims[1], dims[2]}, {out[1], out[2]});

    // Switch to the other camera and capture again.
    if (find.byKey(const Key('switchCamera')).evaluate().isNotEmpty) {
      final before = tester.widget<Text>(find.byKey(const Key('lensLabel'))).data;
      await tester.tap(find.byKey(const Key('switchCamera')));
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntil(tester, () => captureEnabled(tester), reason: 'switched camera ready');
      expect(tester.widget<Text>(find.byKey(const Key('lensLabel'))).data, isNot(before));
    }

    // Change aspect: the configured output changes accordingly.
    await tester.tap(find.byKey(const Key('aspectButton')));
    await tester.pump(const Duration(milliseconds: 300));
    await pumpUntil(tester, () => captureEnabled(tester), reason: 'reopened after aspect change');
    expect(find.text('16:9'), findsOneWidget);

    // Covering the camera with another route releases the camera; popping reopens it.
    final context = tester.element(find.byType(CameraScreen));
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('covering'))));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(await nativeCameraOpen(), isFalse, reason: 'camera must be closed while covered');
    Navigator.of(tester.element(find.text('covering'))).pop();
    await tester.pumpAndSettle();
    await pumpUntil(tester, () => captureEnabled(tester), reason: 'reopened after uncover');

    // Leaving the camera screen releases the camera.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('openCamera')), findsOneWidget);
    expect(await nativeCameraOpen(), isFalse, reason: 'camera must be closed after leaving');
  });
}
