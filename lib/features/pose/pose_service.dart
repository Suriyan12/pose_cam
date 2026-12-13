import 'package:flutter/services.dart';

import 'pose_models.dart';

/// Detects the pose in a reference image on the device (`posecam/pose`, ML Kit, offline).
class PoseService {
  const PoseService([this._channel = const MethodChannel('posecam/pose')]);

  final MethodChannel _channel;

  /// The pose in the image at [path], or null when no person is found.
  /// Throws [PlatformException] when the image can't be read.
  Future<Pose?> detectImage(String path) async {
    final m = await _channel.invokeMapMethod<Object?, Object?>('detectImage', {'path': path});
    return Pose.fromPacked(m?['landmarks']);
  }
}
