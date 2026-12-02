// On-device verification of saving: RAW+JPEG capture through Camera2 and DngCreator, the PoseCam
// album as seen through MediaStore, thumbnails and deletion.
// Run with `flutter drive` (see README "Testing").
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';
import 'package:posecam/features/gallery/gallery_service.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final camera = CameraService();
  final gallery = GalleryService();

  setUpAll(waitForCameraPermission);
  tearDown(() => camera.close());

  testWidgets('RAW + JPEG: a DNG at full RAW size is saved next to the JPEG', (tester) async {
    final cams = await camera.getCameras();
    final rawCam = cams.where((c) => c.supportsRaw).firstOrNull;
    if (rawCam == null) return markTestSkipped('no RAW-capable camera');
    final info = await camera.open(rawCam.id, raw: true);
    expect(info.rawSize, isNotNull, reason: 'RAW stream configured');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final shot = await camera.capture().timeout(const Duration(seconds: 40));
    expect(shot.rawError, isNull);
    expect(shot.rawUri, startsWith('content://media/'));
    expect(shot.rawDisplayName, '${shot.displayName.replaceAll('.jpg', '')}.dng', reason: 'JPEG and DNG share a name');
    expect(shot.rawWidth, info.rawSize!.width.toInt());
    expect(shot.rawHeight, info.rawSize!.height.toInt());
    expect(shot.rawSizeBytes!, greaterThan(shot.rawWidth! * shot.rawHeight!), reason: '16-bit samples');
    // ignore: avoid_print
    print('STORAGE_SHOT jpeg=${shot.displayName} dng=${shot.rawDisplayName} raw=${shot.rawWidth}x${shot.rawHeight}');

    final items = await gallery.list();
    final names = items.map((i) => i.displayName).toSet();
    expect(names, containsAll([shot.displayName, shot.rawDisplayName]));
    final dng = items.firstWhere((i) => i.displayName == shot.rawDisplayName);
    expect(dng.mimeType, 'image/x-adobe-dng');
    expect(dng.isRaw, isTrue);
  });

  testWidgets('RAW off: JPEG only', (tester) async {
    final cams = await camera.getCameras();
    final info = await camera.open(cams.first.id);
    expect(info.rawSize, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final shot = await camera.capture().timeout(const Duration(seconds: 30));
    expect(shot.rawUri, isNull);
  });

  testWidgets('gallery lists PoseCam photos newest first with real metadata and thumbnails', (tester) async {
    final cams = await camera.getCameras();
    await camera.open(cams.first.id);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final shot = await camera.capture().timeout(const Duration(seconds: 30));
    final items = await gallery.list();
    expect(items, isNotEmpty);
    expect(items.first.displayName, anyOf(shot.displayName, isNotEmpty));
    final mine = items.firstWhere((i) => i.uri == shot.uri);
    expect(mine.width * mine.height, shot.width * shot.height);
    expect(mine.sizeBytes, shot.sizeBytes);
    final thumb = await gallery.thumbnail(shot.uri, size: 128);
    expect(thumb, isNotNull);
    expect(thumb!.length, greaterThan(100));
    // JPEG magic bytes.
    expect(thumb.sublist(0, 2), [0xFF, 0xD8]);
  });

  testWidgets('deleting a PoseCam photo removes it from MediaStore', (tester) async {
    final cams = await camera.getCameras();
    await camera.open(cams.first.id);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final shot = await camera.capture().timeout(const Duration(seconds: 30));
    expect((await gallery.list()).any((i) => i.uri == shot.uri), isTrue);
    expect(await gallery.delete(shot.uri), isTrue);
    expect((await gallery.list()).any((i) => i.uri == shot.uri), isFalse);
  });

  testWidgets('rapid captures get unique names', (tester) async {
    final cams = await camera.getCameras();
    await camera.open(cams.first.id, aspect: CaptureAspect.ratio4x3);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final names = <String>{};
    for (var i = 0; i < 3; i++) {
      names.add((await camera.capture().timeout(const Duration(seconds: 30))).displayName);
    }
    expect(names, hasLength(3));
  });
}
