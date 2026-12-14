import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/gallery/gallery_screen.dart';
import 'package:posecam/features/gallery/gallery_service.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_gallery_service.dart';

void main() {
  group('GalleryScreen', () {
    Future<void> pump(WidgetTester tester, FakeGalleryService g) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: PoseCamTheme.dark(),
          home: GalleryScreen(service: g),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('empty state explains where photos go and offers the Gallery app', (tester) async {
      final g = FakeGalleryService();
      await pump(tester, g);
      expect(find.byKey(const Key('galleryEmpty')), findsOneWidget);
      expect(find.textContaining('Pictures/PoseCam'), findsOneWidget);
      expect(find.textContaining('before a reinstall'), findsOneWidget);
      await tester.tap(find.text('Open Gallery app'));
      expect(g.calls.last, 'openGalleryApp');
    });

    testWidgets('lists photos with thumbnails; DNGs are marked; tap opens the viewer', (tester) async {
      final g = FakeGalleryService(
        items: [
          FakeGalleryService.item('PoseCam_20261203_120000.jpg', id: 1),
          FakeGalleryService.item('PoseCam_20261203_120000.dng', mime: 'image/x-adobe-dng', id: 2),
        ],
      );
      await pump(tester, g);
      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('DNG'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gallery_PoseCam_20261203_120000.jpg')));
      expect(g.calls.last, 'view:content://media/external/images/media/1');
    });

    testWidgets('long press deletes only after confirmation', (tester) async {
      final g = FakeGalleryService(items: [FakeGalleryService.item('PoseCam_a.jpg', id: 7)]);
      await pump(tester, g);
      await tester.longPress(find.byKey(const ValueKey('gallery_PoseCam_a.jpg')));
      await tester.pumpAndSettle();
      expect(find.textContaining('cannot be undone'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(g.calls.where((c) => c.startsWith('delete')), isEmpty);

      await tester.longPress(find.byKey(const ValueKey('gallery_PoseCam_a.jpg')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmDeletePhoto')));
      await tester.pumpAndSettle();
      expect(g.calls, contains('delete:content://media/external/images/media/7'));
      expect(find.byKey(const Key('galleryEmpty')), findsOneWidget);
    });

    testWidgets('viewer errors are shown', (tester) async {
      final g = FakeGalleryService(items: [FakeGalleryService.item('x.jpg')])
        ..viewError = const GalleryException('noViewer');
      await pump(tester, g);
      await tester.tap(find.byKey(const ValueKey('gallery_x.jpg')));
      await tester.pumpAndSettle();
      expect(find.text(const GalleryException('noViewer').userMessage), findsOneWidget);
    });
  });

  group('Camera screen saving', () {
    Future<(FakeCameraService, FakeGalleryService, AppPreferences)> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final camera = FakeCameraService();
      final gallery = FakeGalleryService();
      final prefs = AppPreferences.memory();
      await tester.pumpWidget(
        MaterialApp(
          theme: PoseCamTheme.dark(),
          navigatorObservers: [routeObserver],
          home: CameraScreen(service: camera, gallery: gallery, preferences: prefs),
        ),
      );
      await tester.pumpAndSettle();
      return (camera, gallery, prefs);
    }

    Future<void> shoot(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('captureButton')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('saved message offers View; last-photo thumbnail opens the photo', (tester) async {
      final (_, gallery, _) = await pump(tester);
      expect(find.byKey(const Key('lastCaptureThumbnail')), findsNothing);
      await shoot(tester);
      await tester.tap(find.text('View'));
      expect(gallery.calls.last, 'view:content://media/external/images/media/1');
      await tester.pumpAndSettle(const Duration(seconds: 4));
      expect(find.byKey(const Key('lastCaptureThumbnail')), findsOneWidget);
      await tester.tap(find.byKey(const Key('lastCaptureThumbnail')));
      expect(gallery.calls.last, 'view:content://media/external/images/media/1');
    });

    testWidgets('RAW toggle reconfigures with DNG and is remembered', (tester) async {
      final (camera, _, prefs) = await pump(tester);
      await tester.tap(find.byKey(const Key('settingsToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rawOn')));
      await tester.pumpAndSettle();
      expect(camera.calls.last, 'open:0:4:3:raw');
      expect(prefs.raw, isTrue);
      expect(find.text('4080 × 3060 · 12.5 MP · RAW'), findsOneWidget);
      await shoot(tester);
      expect(find.text('Saved to Pictures/PoseCam · 4080×3060 + DNG'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });

    testWidgets('opening a panel dismisses the saved message so it never covers the panel', (tester) async {
      await pump(tester);
      await shoot(tester);
      expect(find.byKey(const Key('savedSnackBar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('proToggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('savedSnackBar')), findsNothing);
      expect(find.byKey(const Key('proPanel')), findsOneWidget);
    });

    testWidgets('saved message shows even without the PoseCam theme (floating set explicitly)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: CameraScreen(
            service: FakeCameraService(),
            gallery: FakeGalleryService(),
            preferences: AppPreferences.memory(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await shoot(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('savedSnackBar')), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });

    testWidgets('RAW toggle hidden on a camera without RAW', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('switchCamera')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settingsToggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rawOn')), findsNothing);
    });

    testWidgets('DNG failure keeps the JPEG and tells the user', (tester) async {
      final (camera, _, prefs) = await pump(tester);
      prefs.raw = true;
      await tester.tap(find.byKey(const Key('settingsToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('rawOn')));
      await tester.pumpAndSettle();
      camera.rawError = 'insufficientStorage';
      await shoot(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('RAW (DNG) file could not be saved'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });

    testWidgets('insufficient storage is reported before anything is captured', (tester) async {
      final (camera, _, _) = await pump(tester);
      camera.captureError = const CameraError(CameraErrorCode.insufficientStorage, '10 MB free, about 60 MB needed');
      await shoot(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Not enough storage space to save the photo.'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });
  });
}
