import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'pose_models.dart';

/// What the subject should do to get closer to the reference placement.
enum PoseHint {
  moveCloser('Move closer'),
  stepBack('Step back'),
  moveLeft('Move left in the frame'),
  moveRight('Move right in the frame'),
  moveUp('Move up in the frame'),
  moveDown('Move down in the frame');

  const PoseHint(this.label);
  final String label;
}

/// How well the live pose matches the placed reference pose.
@immutable
class PoseMatch {
  const PoseMatch({required this.score, required this.boneScores, this.hint});

  /// 0..100.
  final double score;

  /// Per-limb agreement 0..1, for colouring the skeleton. Limbs that the reference doesn't
  /// show are absent.
  final Map<Bone, double> boneScores;

  final PoseHint? hint;
}

/// Compares a live pose with the reference pose, both placed in preview space.
///
/// - **Shape (60%)**: the direction of every limb the reference shows. 0° off scores 1, 90°
///   or more off scores 0. Rotating or resizing the overlay changes the target with it.
/// - **Placement (40%)**: how far each body point is from the same point of the reference,
///   relative to the reference's torso length. At 0.8 torso lengths or more away a point
///   scores 0. This makes "stand where the overlay is" part of the match.
///
/// Limbs or points the reference shows but the camera can't see count as 0, so a matching
/// upper body with the legs cut off doesn't read 100%.
abstract final class PoseMatcher {
  static const shapeWeight = 0.6;
  static const placementWeight = 0.4;
  static const maxAngle = math.pi / 2;
  static const maxDistanceTorsos = 0.8;

  /// Null when there is nothing to compare: the reference shows no torso, or the camera sees
  /// no person (fewer than two torso points).
  static PoseMatch? compare(PlacedPose reference, PlacedPose live) {
    final refTorso = reference.torsoLength;
    if (refTorso == null || refTorso <= 1e-6) return null;
    if (Joint.torso.where(live.has).length < 2) return null;

    final shape = <Bone, double>{};
    for (final b in Bone.values) {
      if (!reference.has(b.from) || !reference.has(b.to)) continue;
      if (!live.has(b.from) || !live.has(b.to)) {
        shape[b] = 0;
        continue;
      }
      final r = reference.points[b.to] - reference.points[b.from];
      final l = live.points[b.to] - live.points[b.from];
      if (r.distance < 1e-9 || l.distance < 1e-9) {
        shape[b] = 0;
        continue;
      }
      shape[b] = (1 - _angleBetween(r, l) / maxAngle).clamp(0.0, 1.0);
    }

    final place = <int, double>{};
    for (final j in Joint.tracked) {
      if (!reference.has(j)) continue;
      if (!live.has(j)) {
        place[j] = 0;
        continue;
      }
      final d = (live.points[j] - reference.points[j]).distance;
      place[j] = (1 - d / (maxDistanceTorsos * refTorso)).clamp(0.0, 1.0);
    }
    if (shape.isEmpty && place.isEmpty) return null;

    double mean(Iterable<double> v) => v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
    final shapeScore = mean(shape.values);
    final placeScore = mean(place.values);
    final total = shape.isEmpty
        ? placeScore
        : place.isEmpty
        ? shapeScore
        : shapeWeight * shapeScore + placementWeight * placeScore;

    final bones = <Bone, double>{
      for (final e in shape.entries)
        e.key: shapeWeight * e.value + placementWeight * mean([place[e.key.from] ?? 0, place[e.key.to] ?? 0]),
    };
    return PoseMatch(score: total * 100, boneScores: bones, hint: _hint(reference, live, refTorso, total));
  }

  /// Placement hint, most important first: distance (size), then left/right, then up/down.
  static PoseHint? _hint(PlacedPose reference, PlacedPose live, double refTorso, double total) {
    if (total >= 0.9) return null;
    final liveTorso = live.torsoLength;
    if (liveTorso != null) {
      final ratio = liveTorso / refTorso;
      if (ratio < 0.85) return PoseHint.moveCloser;
      if (ratio > 1.18) return PoseHint.stepBack;
    }
    final rc = reference.torsoCenter;
    final lc = live.torsoCenter;
    if (rc == null || lc == null) return null;
    final d = (lc - rc) / refTorso;
    if (d.dx.abs() >= 0.3 && d.dx.abs() >= d.dy.abs()) return d.dx > 0 ? PoseHint.moveLeft : PoseHint.moveRight;
    if (d.dy.abs() >= 0.3) return d.dy > 0 ? PoseHint.moveUp : PoseHint.moveDown;
    return null;
  }

  static double _angleBetween(Offset a, Offset b) {
    final cross = a.dx * b.dy - a.dy * b.dx;
    final dot = a.dx * b.dx + a.dy * b.dy;
    return math.atan2(cross, dot).abs();
  }
}
