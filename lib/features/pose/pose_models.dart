import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// One body landmark: position normalized to its image (0..1, may fall slightly outside for
/// points just out of frame) and how likely it is to be visible in the image (0..1).
@immutable
class PoseLandmark {
  const PoseLandmark(this.x, this.y, this.likelihood);

  final double x;
  final double y;
  final double likelihood;

  Offset get offset => Offset(x, y);
}

/// The 33 landmarks of the detector (BlazePose topology), in one image's normalized space.
@immutable
class Pose {
  Pose(List<PoseLandmark> landmarks) : landmarks = List.unmodifiable(landmarks) {
    if (landmarks.length != count) throw ArgumentError('A pose has $count landmarks, got ${landmarks.length}');
  }

  /// From the native wire format: [x, y, likelihood] triples. Returns null for "no person".
  static Pose? fromPacked(Object? packed) {
    if (packed is! List || packed.length < count * 3) return null;
    double at(int i) => (packed[i] as num).toDouble();
    return Pose([for (var i = 0; i < count; i++) PoseLandmark(at(i * 3), at(i * 3 + 1), at(i * 3 + 2))]);
  }

  static const count = 33;

  /// Below this the detector is guessing (point hidden or out of frame).
  static const visibleThreshold = 0.5;

  final List<PoseLandmark> landmarks;

  PoseLandmark operator [](int i) => landmarks[i];

  bool isVisible(int i) => landmarks[i].likelihood >= visibleThreshold;
}

/// Landmark indices used by PoseCam (ML Kit / BlazePose numbering).
abstract final class Joint {
  static const nose = 0;
  static const leftShoulder = 11;
  static const rightShoulder = 12;
  static const leftElbow = 13;
  static const rightElbow = 14;
  static const leftWrist = 15;
  static const rightWrist = 16;
  static const leftHip = 23;
  static const rightHip = 24;
  static const leftKnee = 25;
  static const rightKnee = 26;
  static const leftAnkle = 27;
  static const rightAnkle = 28;

  /// Points compared for position (where the body is in the frame).
  static const tracked = [
    nose,
    leftShoulder,
    rightShoulder,
    leftElbow,
    rightElbow,
    leftWrist,
    rightWrist,
    leftHip,
    rightHip,
    leftKnee,
    rightKnee,
    leftAnkle,
    rightAnkle,
  ];

  static const torso = [leftShoulder, rightShoulder, leftHip, rightHip];
}

/// A limb segment between two landmarks (the skeleton's lines; compared by direction).
enum Bone {
  shoulders(Joint.leftShoulder, Joint.rightShoulder),
  leftUpperArm(Joint.leftShoulder, Joint.leftElbow),
  leftForearm(Joint.leftElbow, Joint.leftWrist),
  rightUpperArm(Joint.rightShoulder, Joint.rightElbow),
  rightForearm(Joint.rightElbow, Joint.rightWrist),
  leftSide(Joint.leftShoulder, Joint.leftHip),
  rightSide(Joint.rightShoulder, Joint.rightHip),
  hips(Joint.leftHip, Joint.rightHip),
  leftThigh(Joint.leftHip, Joint.leftKnee),
  leftShin(Joint.leftKnee, Joint.leftAnkle),
  rightThigh(Joint.rightHip, Joint.rightKnee),
  rightShin(Joint.rightKnee, Joint.rightAnkle);

  const Bone(this.from, this.to);

  final int from;
  final int to;
}

/// A pose in preview space: x and y in units of the preview height (so distances and angles
/// are true to the picture), with x from 0 to the preview aspect (width / height).
@immutable
class PlacedPose {
  const PlacedPose(this.points, this.visible);

  final List<Offset> points;
  final List<bool> visible;

  /// Live camera pose: its frame is the preview, so only the x axis is scaled.
  factory PlacedPose.live(Pose pose, double aspect) => PlacedPose(
    [for (final l in pose.landmarks) Offset(l.x * aspect, l.y)],
    [for (var i = 0; i < Pose.count; i++) pose.isVisible(i)],
  );

  /// Reference pose placed where the overlay draws it: the image fitted (contain) in the
  /// preview, then scaled and rotated about its center, then offset (see OverlayTransform).
  factory PlacedPose.reference(
    Pose pose, {
    required double previewAspect,
    required double imageAspect,
    required Offset offset,
    required double scale,
    required double rotation,
  }) {
    final rect = Size(previewAspect, 1);
    final base = imageAspect > previewAspect ? Size(rect.width, rect.width / imageAspect) : Size(imageAspect, 1.0);
    final center = Offset(rect.width / 2 + offset.dx * rect.width, rect.height / 2 + offset.dy * rect.height);
    final c = math.cos(rotation);
    final s = math.sin(rotation);
    return PlacedPose(
      [
        for (final l in pose.landmarks)
          () {
            final x = (l.x - 0.5) * base.width * scale;
            final y = (l.y - 0.5) * base.height * scale;
            return center + Offset(x * c - y * s, x * s + y * c);
          }(),
      ],
      [for (var i = 0; i < Pose.count; i++) pose.isVisible(i)],
    );
  }

  bool has(int i) => visible[i];

  /// Average shoulder-to-hip length (the body's size), or null when neither side is visible.
  double? get torsoLength {
    final sides = [
      if (has(Joint.leftShoulder) && has(Joint.leftHip)) (points[Joint.leftShoulder] - points[Joint.leftHip]).distance,
      if (has(Joint.rightShoulder) && has(Joint.rightHip))
        (points[Joint.rightShoulder] - points[Joint.rightHip]).distance,
    ];
    return sides.isEmpty ? null : sides.reduce((a, b) => a + b) / sides.length;
  }

  /// Mean of the visible torso points, or null.
  Offset? get torsoCenter {
    final pts = [
      for (final j in Joint.torso)
        if (has(j)) points[j],
    ];
    if (pts.isEmpty) return null;
    return pts.reduce((a, b) => a + b) / pts.length.toDouble();
  }

  /// Preview-normalized (0..1) position of landmark [i], for drawing.
  Offset normalized(int i, double aspect) => Offset(points[i].dx / aspect, points[i].dy);
}
