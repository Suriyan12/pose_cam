import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/home/home_screen.dart';
import 'package:posecam/features/reference/reference_preview_screen.dart';
import 'package:posecam/features/reference/reference_service.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_reference_service.dart';

void main() {
  late Directory tmp;
  late ReferenceImage refA;
  late ReferenceImage refB;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('posecam_home_test');
    refA = testReference(tmp, name: 'a.png');
    refB = testReference(tmp, name: 'b.png', width: 2000, height: 3000);
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<void> pump(WidgetTester tester, FakeReferenceService refs, FakeCameraService camera) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        navigatorObservers: [routeObserver],
        home: HomeScreen(preferences: AppPreferences.memory(), referenceService: refs, cameraService: camera),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('select → preview → use → camera with overlay', (tester) async {
    final refs = FakeReferenceService()..nextPick = refA;
    final camera = FakeCameraService();
    await pump(tester, refs, camera);

    await tester.tap(find.byKey(const Key('selectReference')));
    await tester.pumpAndSettle();
    expect(find.byType(ReferencePreviewScreen), findsOneWidget);
    expect(find.text('3000 × 2000'), findsOneWidget);

    await tester.tap(find.byKey(const Key('useReference')));
    await tester.pumpAndSettle();
    expect(refs.calls, contains('markUsed:${refA.path}'));
    final screen = tester.widget<CameraScreen>(find.byType(CameraScreen));
    expect(screen.reference, refA);
    expect(find.byKey(const Key('referenceOverlayImage')), findsOneWidget);
    // A reference is loaded and pose match is on by default: the session gets pose analysis.
    expect(camera.calls, contains('open:0:4:3:pose'));
  });

  testWidgets('cancelling the picker stays on home', (tester) async {
    final refs = FakeReferenceService();
    await pump(tester, refs, FakeCameraService());
    await tester.tap(find.byKey(const Key('selectReference')));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(ReferencePreviewScreen), findsNothing);
  });

  testWidgets('picker errors are shown with an understandable message', (tester) async {
    final refs = FakeReferenceService()..pickError = const ReferenceException('unsupportedImage', 'x');
    await pump(tester, refs, FakeCameraService());
    await tester.tap(find.byKey(const Key('selectReference')));
    await tester.pumpAndSettle();
    expect(find.text(const ReferenceException('unsupportedImage').userMessage), findsOneWidget);
  });

  testWidgets('backing out of the preview does not open the camera', (tester) async {
    final refs = FakeReferenceService()..nextPick = refA;
    await pump(tester, refs, FakeCameraService());
    await tester.tap(find.byKey(const Key('selectReference')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CameraScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('recent references are listed; tap reuses, long-press removes after confirm', (tester) async {
    final refs = FakeReferenceService(recentList: [refA, refB]);
    await pump(tester, refs, FakeCameraService());
    expect(find.byKey(ValueKey('recent_${refA.path}')), findsOneWidget);
    expect(find.byKey(ValueKey('recent_${refB.path}')), findsOneWidget);

    await tester.longPress(find.byKey(ValueKey('recent_${refB.path}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmDelete')));
    await tester.pumpAndSettle();
    expect(refs.calls, contains('delete:${refB.path}'));
    expect(find.byKey(ValueKey('recent_${refB.path}')), findsNothing);

    await tester.tap(find.byKey(ValueKey('recent_${refA.path}')));
    await tester.pumpAndSettle();
    expect(find.byType(ReferencePreviewScreen), findsOneWidget);
  });

  testWidgets('open camera without reference has no overlay', (tester) async {
    await pump(tester, FakeReferenceService(), FakeCameraService());
    await tester.tap(find.byKey(const Key('openCamera')));
    await tester.pumpAndSettle();
    expect(tester.widget<CameraScreen>(find.byType(CameraScreen)).reference, isNull);
    expect(find.byKey(const Key('overlayOpacity')), findsNothing);
  });
}
