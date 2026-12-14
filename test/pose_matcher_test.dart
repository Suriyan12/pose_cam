import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/features/pose/pose_matcher.dart';
import 'package:posecam/features/pose/pose_models.dart';

import 'fakes/fake_pose_service.dart';

PlacedPose live(Map<int, Offset> joints, {Set<int> hidden = const {}}) =>
    PlacedPose.live(poseFrom(joints, hidden: hidden), 1);

PlacedPose ref(Map<int, Offset> joints, {Set<int> hidden = const {}}) => PlacedPose.reference(
  poseFrom(joints, hidden: hidden),
  previewAspect: 1,
  imageAspect: 1,
  offset: Offset.zero,
  scale: 1,
  rotation: 0,
);

Map<int, Offset> moved(Map<int, Offset> j, Offset by) => {for (final e in j.entries) e.key: e.value + by};

Map<int, Offset> scaled(Map<int, Offset> j, double s, {Offset about = const Offset(0.5, 0.6)}) => {
  for (final e in j.entries) e.key: about + (e.value - about) * s,
};

void main() {
  group('Pose wire format', () {
    test('packed triples round-trip; missing or short data means no person', () {
      final p = poseFrom(standingJoints);
      final back = Pose.fromPacked(packPose(p))!;
      expect(back[Joint.leftWrist].offset, standingJoints[Joint.leftWrist]);
      expect(back.isVisible(Joint.leftWrist), isTrue);
      expect(back.isVisible(2 /* left eye */), isFalse);
      expect(Pose.fromPacked(null), isNull);
      expect(Pose.fromPacked([0.1, 0.2]), isNull);
    });
  });

  group('reference placement follows the overlay', () {
    final p = poseFrom({...standingJoints, Joint.nose: const Offset(0.5, 0.5)});

    test('a landscape image is letterboxed in a portrait preview', () {
      // Preview 3:4 (aspect 0.75), image 3:2: fitted width = 0.75, height = 0.5, centered.
      final placed = PlacedPose.reference(
        p,
        previewAspect: 0.75,
        imageAspect: 1.5,
        offset: Offset.zero,
        scale: 1,
        rotation: 0,
      );
      expect(placed.normalized(Joint.nose, 0.75), const Offset(0.5, 0.5));
      // Image top-left corner (0,0) lands at y = 0.25 of the preview.
      final corner = PlacedPose.reference(
        poseFrom({...standingJoints, Joint.nose: Offset.zero}),
        previewAspect: 0.75,
        imageAspect: 1.5,
        offset: Offset.zero,
        scale: 1,
        rotation: 0,
      ).normalized(Joint.nose, 0.75);
      expect(corner.dx, closeTo(0, 1e-9));
      expect(corner.dy, closeTo(0.25, 1e-9));
    });

    test('offset, scale and rotation move the pose like the overlay image', () {
      final base = PlacedPose.reference(
        p,
        previewAspect: 1,
        imageAspect: 1,
        offset: Offset.zero,
        scale: 1,
        rotation: 0,
      );
      final moved = PlacedPose.reference(
        p,
        previewAspect: 1,
        imageAspect: 1,
        offset: const Offset(0.1, -0.2),
        scale: 1,
        rotation: 0,
      );
      expect(
        moved.points[Joint.leftWrist] - base.points[Joint.leftWrist],
        within(distance: 1e-9, from: const Offset(0.1, -0.2)),
      );

      final big = PlacedPose.reference(p, previewAspect: 1, imageAspect: 1, offset: Offset.zero, scale: 2, rotation: 0);
      // Image center stays put; everything else doubles its distance from it.
      expect(
        big.points[Joint.leftWrist],
        within(
          distance: 1e-9,
          from: const Offset(0.5, 0.5) + (standingJoints[Joint.leftWrist]! - const Offset(0.5, 0.5)) * 2,
        ),
      );

      final turned = PlacedPose.reference(
        p,
        previewAspect: 1,
        imageAspect: 1,
        offset: Offset.zero,
        scale: 1,
        rotation: math.pi / 2,
      );
      // 90° clockwise on screen (y down): a point right of center ends up below it.
      final right = PlacedPose.reference(
        poseFrom({...standingJoints, Joint.nose: const Offset(0.7, 0.5)}),
        previewAspect: 1,
        imageAspect: 1,
        offset: Offset.zero,
        scale: 1,
        rotation: math.pi / 2,
      );
      expect(turned.points[Joint.nose], within(distance: 1e-9, from: const Offset(0.5, 0.5)));
      expect(right.points[Joint.nose], within(distance: 1e-9, from: const Offset(0.5, 0.7)));
    });
  });

  group('PoseMatcher', () {
    test('the same pose in the same place scores 100 with no hint', () {
      final m = PoseMatcher.compare(ref(standingJoints), live(standingJoints))!;
      expect(m.score, closeTo(100, 1e-9));
      expect(m.hint, isNull);
      expect(m.boneScores.values, everyElement(closeTo(1, 1e-9)));
    });

    test('a raised arm lowers the score and marks that arm', () {
      final raised = {
        ...standingJoints,
        Joint.leftElbow: const Offset(0.62, 0.18), // upper arm up and out
        Joint.leftWrist: const Offset(0.66, 0.05),
      };
      final m = PoseMatcher.compare(ref(standingJoints), live(raised))!;
      expect(m.score, lessThan(90));
      expect(m.score, greaterThan(50));
      expect(m.boneScores[Bone.leftUpperArm], lessThan(0.4));
      expect(m.boneScores[Bone.rightUpperArm], closeTo(1, 1e-9));
    });

    test('limb direction score falls linearly to 0 at 90 degrees', () {
      // Forearm turned exactly 90°: that bone's shape part is 0.
      final e = standingJoints[Joint.leftElbow]!;
      final w = standingJoints[Joint.leftWrist]!;
      final d = w - e;
      final turned = {...standingJoints, Joint.leftWrist: e + Offset(-d.dy, d.dx)};
      final m = PoseMatcher.compare(ref(standingJoints), live(turned))!;
      // Bone score = 0.6 * shape(0) + 0.4 * mean(placement of elbow (1) and wrist (<1)).
      expect(m.boneScores[Bone.leftForearm], lessThan(0.4));
      expect(m.boneScores[Bone.leftForearm], greaterThan(0.2));
    });

    test('same pose but shifted: shape is perfect, placement drops, hint says which way', () {
      final m = PoseMatcher.compare(ref(standingJoints), live(moved(standingJoints, const Offset(0.15, 0))))!;
      // Each point is 0.15 away; torso (shoulder→hip) = √(0.02² + 0.3²); a point scores
      // 1 - distance / (0.8 torsos).
      final torso = math.sqrt(0.02 * 0.02 + 0.3 * 0.3);
      expect(m.score, closeTo(100 * (0.6 + 0.4 * (1 - 0.15 / (0.8 * torso))), 1e-6));
      expect(m.hint, PoseHint.moveLeft);
      final left = PoseMatcher.compare(ref(standingJoints), live(moved(standingJoints, const Offset(-0.15, 0))))!;
      expect(left.hint, PoseHint.moveRight);
    });

    test('too small means move closer, too big means step back', () {
      expect(PoseMatcher.compare(ref(standingJoints), live(scaled(standingJoints, 0.7)))!.hint, PoseHint.moveCloser);
      expect(PoseMatcher.compare(ref(standingJoints), live(scaled(standingJoints, 1.4)))!.hint, PoseHint.stepBack);
    });

    test('limbs the camera cannot see count against the score; limbs the reference hides are ignored', () {
      const legs = {Joint.leftKnee, Joint.rightKnee, Joint.leftAnkle, Joint.rightAnkle};
      final cut = PoseMatcher.compare(ref(standingJoints), live(standingJoints, hidden: legs))!;
      expect(cut.score, lessThan(75));
      expect(cut.boneScores[Bone.leftShin], 0);

      final refNoLegs = PoseMatcher.compare(ref(standingJoints, hidden: legs), live(standingJoints))!;
      expect(refNoLegs.score, closeTo(100, 1e-9));
      expect(refNoLegs.boneScores.containsKey(Bone.leftShin), isFalse);
    });

    test('nothing to compare: no torso in the reference, or no person in view', () {
      expect(PoseMatcher.compare(ref(standingJoints, hidden: Joint.torso.toSet()), live(standingJoints)), isNull);
      expect(PoseMatcher.compare(ref(standingJoints), live(standingJoints, hidden: {...Joint.torso})), isNull);
    });
  });
}
