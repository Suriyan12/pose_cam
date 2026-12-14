import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/reference/reference_service.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_reference_service.dart';

final _overlayImage = find.byKey(const Key('referenceOverlayImage'));

void main() {
  late Directory tmp;
  late ReferenceImage reference;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('posecam_overlay_test');
    reference = testReference(tmp); // 3:2 landscape reference
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<FakeCameraService> pump(WidgetTester tester, {ReferenceImage? ref}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final service = FakeCameraService();
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        navigatorObservers: [routeObserver],
        home: CameraScreen(service: service, reference: ref),
      ),
    );
    await tester.pumpAndSettle();
    return service;
  }

  Rect previewRect(WidgetTester tester) => tester.getRect(find.byType(Texture));

  testWidgets('no reference: no overlay or overlay controls', (tester) async {
    await pump(tester);
    expect(_overlayImage, findsNothing);
    expect(find.byKey(const Key('overlayOpacity')), findsNothing);
  });

  testWidgets('reference is fitted, centered and clipped to the preview rect', (tester) async {
    await pump(tester, ref: reference);
    final preview = previewRect(tester);
    final image = tester.getRect(_overlayImage);
    expect(image.center.dx, closeTo(preview.center.dx, 0.5));
    expect(image.center.dy, closeTo(preview.center.dy, 0.5));
    expect(image.width, closeTo(preview.width, 0.5), reason: 'landscape image fits the portrait rect width');
    expect(image.height, closeTo(preview.width * 2 / 3, 0.5));
  });

  testWidgets('opacity slider updates opacity (default 45%)', (tester) async {
    await pump(tester, ref: reference);
    expect(find.text('45%'), findsOneWidget);
    final slider = find.byKey(const Key('overlayOpacity'));
    await tester.tapAt(tester.getCenter(slider) + Offset(tester.getSize(slider).width / 2 - 24, 0));
    await tester.pump();
    final label = tester.widget<Text>(find.byKey(const Key('overlayOpacityLabel'))).data!;
    expect(int.parse(label.replaceAll('%', '')), greaterThan(85));
    final img = tester.widget<Image>(_overlayImage);
    expect(img.color!.a, greaterThan(0.85));
  });

  testWidgets('drag moves the overlay; reset all restores it', (tester) async {
    await pump(tester, ref: reference);
    final before = tester.getRect(_overlayImage).center;
    await tester.dragFrom(previewRect(tester).center, const Offset(80, -120));
    await tester.pumpAndSettle();
    final after = tester.getRect(_overlayImage).center;
    // Drag start slop is consumed by the recognizer, so allow some tolerance.
    expect(after.dx - before.dx, closeTo(80, 25));
    expect(after.dy - before.dy, closeTo(-120, 25));

    await tester.tap(find.byKey(const Key('overlayReset')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset all'));
    await tester.pumpAndSettle();
    expect(tester.getRect(_overlayImage).center.dx, closeTo(before.dx, 0.5));
    expect(tester.getRect(_overlayImage).center.dy, closeTo(before.dy, 0.5));
  });

  testWidgets('pinch scales the overlay', (tester) async {
    await pump(tester, ref: reference);
    final before = tester.getRect(_overlayImage).width;
    final c = previewRect(tester).center;
    final a = await tester.startGesture(c - const Offset(40, 0), pointer: 1);
    final b = await tester.startGesture(c + const Offset(40, 0), pointer: 2);
    await tester.pump();
    for (var i = 1; i <= 10; i++) {
      await a.moveTo(c - Offset(40.0 + i * 8, 0));
      await b.moveTo(c + Offset(40.0 + i * 8, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(_overlayImage).width, greaterThan(before * 1.5));
  });

  testWidgets('locked overlay does not move', (tester) async {
    await pump(tester, ref: reference);
    await tester.tap(find.byKey(const Key('overlayLock')));
    await tester.pump();
    final before = tester.getRect(_overlayImage).center;
    await tester.dragFrom(previewRect(tester).center, const Offset(80, 80));
    await tester.pumpAndSettle();
    expect(tester.getRect(_overlayImage).center, before);
  });

  testWidgets('opening the reset menu (a popup route) does not release the camera', (tester) async {
    final service = await pump(tester, ref: reference);
    final callsBefore = service.calls.length;
    await tester.tap(find.byKey(const Key('overlayReset')));
    await tester.pumpAndSettle();
    expect(find.text('Reset all'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5)); // dismiss
    await tester.pumpAndSettle();
    expect(service.calls.skip(callsBefore), isNot(contains('close')));
    expect(service.openCameraId, isNotNull);
  });

  testWidgets('hide and show', (tester) async {
    await pump(tester, ref: reference);
    await tester.tap(find.byKey(const Key('overlayVisibility')));
    await tester.pump();
    expect(_overlayImage, findsNothing);
    await tester.tap(find.byKey(const Key('overlayVisibility')));
    await tester.pump();
    expect(_overlayImage, findsOneWidget);
  });

  testWidgets('full-screen reference view opens and closes', (tester) async {
    await pump(tester, ref: reference);
    await tester.tap(find.byKey(const Key('overlayFullScreen')));
    await tester.pump();
    expect(find.byKey(const Key('referenceFullScreen')), findsOneWidget);
    await tester.tap(find.byTooltip('Close reference'));
    await tester.pump();
    expect(find.byKey(const Key('referenceFullScreen')), findsNothing);
  });

  testWidgets('overlay keeps its relative position when the aspect changes', (tester) async {
    await pump(tester, ref: reference);
    await tester.dragFrom(previewRect(tester).center, const Offset(60, 0));
    await tester.pumpAndSettle();
    double relX() {
      final p = previewRect(tester);
      return (tester.getRect(_overlayImage).center.dx - p.left) / p.width;
    }

    final before = relX();
    await tester.tap(find.byKey(const Key('aspectButton')));
    await tester.pumpAndSettle();
    expect(relX(), closeTo(before, 0.01));
  });

  testWidgets('capturing with an overlay uses the native capture, nothing is composited', (tester) async {
    final service = await pump(tester, ref: reference);
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(service.calls.where((c) => c == 'capture'), hasLength(1));
    expect(find.textContaining('Saved to Pictures/PoseCam'), findsOneWidget);
    // The confirmation floats over the preview, never over the overlay controls or the shutter.
    // Measure the visible card (the SnackBar widget's own box includes its margin).
    final snack = tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);
    expect(snack.bottom, lessThanOrEqualTo(tester.getRect(find.byKey(const Key('overlayVisibility'))).top));
    expect(snack.bottom, lessThan(tester.getRect(find.byKey(const Key('captureButton'))).top));
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });
}
