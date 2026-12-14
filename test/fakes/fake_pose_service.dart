import 'dart:async';
import 'dart:ui';

import 'package:posecam/features/pose/pose_models.dart';
import 'package:posecam/features/pose/pose_service.dart';

/// A person standing, arms slightly out, facing the camera (image-normalized coordinates).
const standingJoints = <int, Offset>{
  Joint.nose: Offset(0.5, 0.15),
  Joint.leftShoulder: Offset(0.55, 0.3),
  Joint.rightShoulder: Offset(0.45, 0.3),
  Joint.leftElbow: Offset(0.58, 0.45),
  Joint.rightElbow: Offset(0.42, 0.45),
  Joint.leftWrist: Offset(0.6, 0.58),
  Joint.rightWrist: Offset(0.4, 0.58),
  Joint.leftHip: Offset(0.53, 0.6),
  Joint.rightHip: Offset(0.47, 0.6),
  Joint.leftKnee: Offset(0.53, 0.78),
  Joint.rightKnee: Offset(0.47, 0.78),
  Joint.leftAnkle: Offset(0.53, 0.95),
  Joint.rightAnkle: Offset(0.47, 0.95),
};

/// Builds a pose from [joints]; every other landmark (and any in [hidden]) is not visible.
Pose poseFrom(Map<int, Offset> joints, {Set<int> hidden = const {}}) => Pose([
  for (var i = 0; i < Pose.count; i++)
    joints.containsKey(i) && !hidden.contains(i)
        ? PoseLandmark(joints[i]!.dx, joints[i]!.dy, 0.99)
        : PoseLandmark(joints[i]?.dx ?? 0.5, joints[i]?.dy ?? 0.5, 0.05),
]);

/// Wire format of [pose] (what the native side sends).
List<double> packPose(Pose pose) => [
  for (final l in pose.landmarks) ...[l.x, l.y, l.likelihood],
];

class FakePoseService implements PoseService {
  FakePoseService({this.pose, this.error});

  Pose? pose;
  Exception? error;
  Completer<void>? gate;
  final detected = <String>[];

  @override
  Future<Pose?> detectImage(String path) async {
    detected.add(path);
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    return pose;
  }
}
