// On-device test of live pose analysis (Phase 11) through the real platform channels.
// Run with `flutter drive` (see README "Testing"): the host driver grants CAMERA over adb.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_service.dart';
import 'package:posecam/features/pose/pose_service.dart';

import 'support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final service = CameraService();

  setUpAll(waitForCameraPermission);
  tearDown(() async {
    await service.setPoseDetection(false);
    await service.close();
  });

  /// Pose events received during [window].
  Future<List<PoseEvent>> collect(Duration window) async {
    final events = <PoseEvent>[];
    final sub = service.events.where((e) => e is PoseEvent).cast<PoseEvent>().listen(events.add);
    await Future<void>.delayed(window);
    await sub.cancel();
    return events;
  }

  void expectWellFormed(List<PoseEvent> events) {
    for (final e in events) {
      final l = e.landmarks;
      if (l == null) continue;
      expect(l.length, 33 * 3);
      for (final v in l) {
        expect((v as num).isFinite, isTrue);
      }
    }
  }

  testWidgets('every camera streams live pose results while detection is on, and none when off', (tester) async {
    final cameras = await service.getCameras();
    for (final camera in cameras) {
      final info = await service.open(camera.id, poseAnalysis: true);
      expect(info.poseAnalysis, isTrue, reason: 'camera ${camera.id} dropped the analysis stream');

      await service.setPoseDetection(true);
      // The first detection loads the model (seconds on an emulator).
      final warmup = Stopwatch()..start();
      await service.events.firstWhere((e) => e is PoseEvent).timeout(const Duration(seconds: 20));
      debugPrint('camera ${camera.id}: first pose result after ${warmup.elapsedMilliseconds} ms');
      final on = await collect(const Duration(seconds: 4));
      final people = on.where((e) => e.landmarks != null).length;
      debugPrint('camera ${camera.id}: ${on.length} pose results in 4 s (${(on.length / 4).toStringAsFixed(1)}/s), '
          '$people with a person');
      expect(on.length, greaterThanOrEqualTo(2), reason: 'camera ${camera.id}');
      expectWellFormed(on);

      // A full-size still still works with the analysis stream in the session.
      final result = await service.capture().timeout(const Duration(seconds: 30));
      expect(result.width, info.stillSize.width.toInt());
      expect(result.height, info.stillSize.height.toInt());

      await service.setPoseDetection(false);
      await Future<void>.delayed(const Duration(milliseconds: 400)); // in-flight result
      final off = await collect(const Duration(milliseconds: 1500));
      expect(off, isEmpty, reason: 'camera ${camera.id} kept detecting while off');
    }
  });

  testWidgets('pose analysis together with RAW opens (or falls back to JPEG + pose cleanly)', (tester) async {
    final cameras = await service.getCameras();
    final rawCams = cameras.where((c) => c.supportsRaw).toList();
    if (rawCams.isEmpty) {
      debugPrint('no RAW camera: skipped');
      return;
    }
    final warnings = <String>[];
    final sub = service.events.where((e) => e is CameraWarningEvent).listen((e) => warnings.add((e as CameraWarningEvent).code));
    final info = await service.open(rawCams.first.id, raw: true, poseAnalysis: true);
    debugPrint('RAW + pose on camera ${info.cameraId}: raw=${info.rawSize}, pose=${info.poseAnalysis}, warnings=$warnings');
    expect(info.poseAnalysis || warnings.contains('poseUnavailable'), isTrue);
    final result = await service.capture().timeout(const Duration(seconds: 30));
    expect(result.sizeBytes, greaterThan(0));
    await sub.cancel();
  });

  testWidgets('reference detection: an image without a person returns no pose', (tester) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 600, 400), Paint()..color = const Color(0xFF3366AA));
    canvas.drawCircle(const Offset(300, 200), 120, Paint()..color = const Color(0xFFFFCC00));
    final image = await recorder.endRecording().toImage(600, 400);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('${Directory.systemTemp.path}/posecam_no_person.png')..writeAsBytesSync(png!.buffer.asUint8List());
    final pose = await const PoseService().detectImage(file.path);
    expect(pose, isNull);
  });
}
