// End-to-end UI flow on a real device/emulator: home → camera → capture → save confirmation,
// camera switching, aspect change, camera release when covered / closed, and the reference
// overlay over the live native preview.
// Run with `flutter drive` (see README "Testing"): the host driver grants CAMERA over adb.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/camera/camera_service.dart';
import 'package:posecam/features/camera/widgets/capture_button.dart';
import 'package:posecam/features/reference/reference_service.dart';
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
    expect(outputText, matches(RegExp(r'^\d+ × \d+ · [\d.]+ MP$')));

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

  testWidgets('reference overlay over the live preview; capture still works', (tester) async {
    // The system photo picker cannot be driven from a Flutter test, so the reference file is
    // written directly (same shape as the native store's output).
    final file = File('${Directory.systemTemp.path}/it_reference.png')
      ..writeAsBytesSync(base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    final reference = ReferenceImage(path: file.path, width: 1200, height: 1600);
    await tester.pumpWidget(MaterialApp(home: CameraScreen(reference: reference)));
    await pumpUntil(tester, () => captureEnabled(tester), reason: 'camera ready with overlay');
    expect(find.byType(Texture), findsOneWidget);
    expect(find.byKey(const Key('referenceOverlayImage')), findsOneWidget);

    // Overlay rect is inside the preview rect (clipped to the capture frame).
    final preview = tester.getRect(find.byType(Texture));
    final overlay = tester.getRect(find.byKey(const Key('referenceOverlayImage')));
    expect(preview.inflate(1).contains(overlay.topLeft) && preview.inflate(1).contains(overlay.bottomRight), isTrue);

    await tester.dragFrom(preview.center, const Offset(60, 40));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const Key('referenceOverlayImage'))).center, isNot(overlay.center));

    await tester.tap(find.byKey(const Key('captureButton')));
    await pumpUntil(tester, () => find.textContaining('Saved to Pictures/PoseCam').evaluate().isNotEmpty,
        reason: 'saved snackbar with overlay visible');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    file.deleteSync();
  });
}
