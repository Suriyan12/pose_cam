import 'package:flutter/material.dart';

import '../camera_models.dart';

/// How the raw preview texture must be rotated/mirrored to appear upright in a portrait UI.
@immutable
class PreviewTransform {
  const PreviewTransform({required this.quarterTurns, required this.mirror, required this.displaySize});

  /// The app UI is portrait-locked, so only the sensor orientation matters (device natural
  /// orientation is portrait on phones).
  ///
  /// - SurfaceTexture backend (`handlesCropAndRotation == true`): the camera's buffer transform,
  ///   including front-camera mirroring, is applied by Flutter. Nothing to do.
  /// - ImageReader backend (Impeller): buffers arrive in raw sensor orientation. Rotate clockwise
  ///   by SENSOR_ORIENTATION; front cameras are additionally mirrored horizontally so the preview
  ///   behaves like a mirror (matching the stock camera convention). The saved photo is NOT
  ///   mirrored.
  factory PreviewTransform.of(CameraOpenInfo info) {
    final swap = info.sensorOrientation % 180 != 0;
    final w = info.previewSize.width;
    final h = info.previewSize.height;
    final display = swap ? Size(h, w) : Size(w, h);
    if (info.handlesCropAndRotation) {
      return PreviewTransform(quarterTurns: 0, mirror: false, displaySize: display);
    }
    return PreviewTransform(
      quarterTurns: (info.sensorOrientation ~/ 90) % 4,
      mirror: info.facing == CameraFacing.front,
      displaySize: display,
    );
  }

  final int quarterTurns;
  final bool mirror;

  /// Upright preview size (portrait for typical phone sensors).
  final Size displaySize;

  double get aspectRatio => displaySize.width / displaySize.height;
}

/// Shows the native camera stream (a Flutter [Texture]) upright, letterboxed to the capture
/// aspect ratio so the visible area matches the photo's field of view.
class CameraPreview extends StatelessWidget {
  const CameraPreview({super.key, required this.info});

  final CameraOpenInfo info;

  @override
  Widget build(BuildContext context) {
    final t = PreviewTransform.of(info);
    Widget preview = Texture(textureId: info.textureId, filterQuality: FilterQuality.medium);
    if (t.quarterTurns != 0) preview = RotatedBox(quarterTurns: t.quarterTurns, child: preview);
    if (t.mirror) preview = Transform.flip(flipX: true, child: preview);
    return Center(child: AspectRatio(aspectRatio: t.aspectRatio, child: preview));
  }
}
