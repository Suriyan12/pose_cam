import 'package:flutter/material.dart';

import '../camera_models.dart';

/// How the raw preview texture must be rotated/mirrored to appear upright in a portrait UI.
@immutable
class PreviewTransform {
  const PreviewTransform({required this.quarterTurns, required this.mirror, required this.displaySize});

  /// The app UI is portrait-locked, so only the sensor orientation matters (device natural
  /// orientation is portrait on phones).
  ///
  /// PoseCam shows the front camera **unmirrored**: the preview is exactly what will be saved,
  /// so aligning with a reference in the preview gives the same alignment in the photo
  /// (product decision, see docs/ARCHITECTURE.md).
  ///
  /// - ImageReader backend (Impeller, all supported API levels in practice): buffers arrive in
  ///   raw sensor orientation and unmirrored. Rotate clockwise by SENSOR_ORIENTATION.
  /// - SurfaceTexture backend (`handlesCropAndRotation == true`): the framework applies the
  ///   camera's buffer transform, which mirrors front cameras; flip it back.
  factory PreviewTransform.of(CameraOpenInfo info) {
    final swap = info.sensorOrientation % 180 != 0;
    final w = info.previewSize.width;
    final h = info.previewSize.height;
    final display = swap ? Size(h, w) : Size(w, h);
    if (info.handlesCropAndRotation) {
      return PreviewTransform(quarterTurns: 0, mirror: info.facing == CameraFacing.front, displaySize: display);
    }
    return PreviewTransform(quarterTurns: (info.sensorOrientation ~/ 90) % 4, mirror: false, displaySize: display);
  }

  final int quarterTurns;
  final bool mirror;

  /// Upright preview size (portrait for typical phone sensors).
  final Size displaySize;

  double get aspectRatio => displaySize.width / displaySize.height;
}

/// The largest rect with [aspectRatio] (width / height) centered inside [box]: where the preview
/// (and therefore the capture frame) is drawn.
Rect fitPreviewRect(Size box, double aspectRatio) {
  if (box.isEmpty || aspectRatio <= 0) return Rect.zero;
  var w = box.width;
  var h = w / aspectRatio;
  if (h > box.height) {
    h = box.height;
    w = h * aspectRatio;
  }
  return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
}

/// The native camera stream (a Flutter [Texture]) upright, filling its parent. The parent sizes
/// it to [PreviewTransform.aspectRatio] (see [fitPreviewRect]).
class CameraPreview extends StatelessWidget {
  const CameraPreview({super.key, required this.info});

  final CameraOpenInfo info;

  @override
  Widget build(BuildContext context) {
    final t = PreviewTransform.of(info);
    Widget preview = Texture(textureId: info.textureId, filterQuality: FilterQuality.medium);
    if (t.quarterTurns != 0) preview = RotatedBox(quarterTurns: t.quarterTurns, child: preview);
    if (t.mirror) preview = Transform.flip(flipX: true, child: preview);
    return preview;
  }
}
