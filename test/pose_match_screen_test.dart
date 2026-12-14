import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/pose/pose_controller.dart';
import 'package:posecam/features/pose/pose_models.dart';
import 'package:posecam/features/reference/reference_service.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_pose_service.dart';
import 'fakes/fake_reference_service.dart';

final _badge = find.byKey(const Key('poseMatchText'));
final _skeleton = find.byKey(const Key('poseSkeleton'));

/// The fake back camera's upright preview is 1080×1440.
const _previewAspect = 0.75;

void main() {
  late Directory tmp;
  late ReferenceImage reference;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('posecam_pose_test');
    reference = testReference(tmp); // 3:2 landscape
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));
  setUp(PoseController.cache.clear);

  Future<(FakeCameraService, FakePoseService, AppPreferences)> pump(
    WidgetTester tester, {
    FakePoseService? poses,
    AppPreferences? prefs,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final camera = FakeCameraService();
    final poseService = poses ?? FakePoseService(pose: poseFrom(standingJoints));
    final preferences = prefs ?? AppPreferences.memory();
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        navigatorObservers: [routeObserver],
        home: CameraScreen(service: camera, reference: reference, preferences: preferences, poseService: poseService),
      ),
    );
    await tester.pumpAndSettle();
    return (camera, poseService, preferences);
  }

  /// What the camera would report for a person standing exactly where the overlay draws the
  /// reference person (optionally shifted, in preview fractions).
  List<double> liveMatchingOverlay({Offset shift = Offset.zero}) {
    final placed = PlacedPose.reference(
      poseFrom(standingJoints),
      previewAspect: _previewAspect,
      imageAspect: reference.aspectRatio,
      offset: Offset.zero,
      scale: 1,
      rotation: 0,
    );
    return [
      for (var i = 0; i < Pose.count; i++)
        ...() {
          final n = placed.normalized(i, _previewAspect) + shift;
          return [n.dx, n.dy, placed.has(i) ? 0.99 : 0.05];
        }(),
    ];
  }

  testWidgets('reads the reference pose, then waits for a person; detection runs only then', (tester) async {
    final poses = FakePoseService(pose: poseFrom(standingJoints))..gate = Completer<void>();
    final (camera, _, _) = await pump(tester, poses: poses);
    expect(camera.calls, contains('open:0:4:3:pose'));
    expect(find.text('Reading reference pose…'), findsOneWidget);
    expect(camera.poseDetection, isFalse);

    poses.gate!.complete();
    await tester.pumpAndSettle();
    expect(poses.detected, [reference.path]);
    expect(find.text('No person in view'), findsOneWidget);
    expect(camera.poseDetection, isTrue);
  });

  testWidgets('a person matching the overlay scores 100%, even at 0% opacity', (tester) async {
    final (camera, _, _) = await pump(tester);
    camera.emit(PoseEvent(liveMatchingOverlay()));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_badge).data, '100% match');
    expect(find.byKey(const Key('poseHint')), findsNothing);
    expect(_skeleton, findsOneWidget);

    tester.widget<Slider>(find.byKey(const Key('overlayOpacity'))).onChanged!(0);
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    expect(tester.widget<Text>(_badge).data, '100% match');

    // Hiding the reference image doesn't stop pose match either.
    await tester.tap(find.byKey(const Key('overlayVisibility')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_badge).data, '100% match');

    camera.emit(const PoseEvent(null));
    await tester.pumpAndSettle();
    expect(find.text('No person in view'), findsOneWidget);
  });

  testWidgets('a person off to one side gets a lower score and a hint', (tester) async {
    final (camera, _, _) = await pump(tester);
    camera.emit(PoseEvent(liveMatchingOverlay(shift: const Offset(0.12, 0))));
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(_badge).data!;
    final score = int.parse(text.split('%').first);
    expect(score, inInclusiveRange(60, 95));
    expect(find.text('Move left in the frame'), findsOneWidget);
  });

  testWidgets('moving the overlay changes the target', (tester) async {
    final (camera, _, _) = await pump(tester);
    camera.emit(PoseEvent(liveMatchingOverlay()));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_badge).data, '100% match');
    // Drag the overlay to the right: the same live person no longer stands on the target.
    await tester.drag(find.byKey(const Key('previewGestureLayer')), const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(_badge).data, isNot('100% match'));
  });

  testWidgets('a reference without a person says so and never starts detection', (tester) async {
    final (camera, _, _) = await pump(tester, poses: FakePoseService());
    expect(find.text('No pose found in reference'), findsOneWidget);
    expect(camera.poseDetection, isFalse);
    expect(_skeleton, findsOneWidget); // empty: nothing to draw
  });

  testWidgets('pose match can be turned off: no analysis stream, badge or skeleton', (tester) async {
    final prefs = AppPreferences.memory()..poseMatch = false;
    final (camera, poses, _) = await pump(tester, prefs: prefs);
    expect(camera.calls, contains('open:0:4:3'));
    expect(camera.calls.any((c) => c.endsWith(':pose')), isFalse);
    expect(_badge, findsNothing);
    expect(find.byKey(const Key('poseSkeletonToggle')), findsNothing);
    expect(poses.detected, isEmpty);

    prefs.poseMatch = true;
    await tester.pumpAndSettle();
    expect(camera.calls.last, 'open:0:4:3:pose');
    expect(find.text('No person in view'), findsOneWidget);
  });

  testWidgets('skeleton toggle hides the skeleton and is remembered', (tester) async {
    final (camera, _, prefs) = await pump(tester);
    camera.emit(PoseEvent(liveMatchingOverlay()));
    await tester.pumpAndSettle();
    expect(_skeleton, findsOneWidget);
    await tester.tap(find.byKey(const Key('poseSkeletonToggle')));
    await tester.pumpAndSettle();
    expect(_skeleton, findsNothing);
    expect(prefs.poseSkeleton, isFalse);
    expect(tester.widget<Text>(_badge).data, '100% match'); // the score stays
  });

  testWidgets('leaving the camera stops detection', (tester) async {
    final (camera, _, _) = await pump(tester);
    expect(camera.poseDetection, isTrue);
    await tester.pumpWidget(const SizedBox()); // camera screen disposed
    await tester.pumpAndSettle();
    expect(camera.poseDetection, isFalse);
  });
}
