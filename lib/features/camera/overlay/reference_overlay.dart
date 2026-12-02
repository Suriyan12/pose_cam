import 'dart:io';

import 'package:flutter/material.dart';

import '../../reference/reference_service.dart';
import 'overlay_controller.dart';

/// Draws the reference image over the preview rect. Purely visual: it is a Flutter layer above
/// the camera texture and has no path into the native still-capture pipeline.
///
/// Opacity is applied by modulating the image colour rather than with an `Opacity` widget, so
/// slider changes don't allocate an offscreen layer; the `RepaintBoundary` keeps overlay
/// repaints from touching the rest of the camera UI.
class ReferenceOverlay extends StatelessWidget {
  const ReferenceOverlay({super.key, required this.reference, required this.controller});

  final ReferenceImage reference;
  final OverlayController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final rect = constraints.biggest;
      final base = OverlayTransform.fittedSize(rect, reference.aspectRatio);
      return RepaintBoundary(
        child: ClipRect(
          child: ListenableBuilder(
            listenable: controller,
            builder: (context, _) {
              if (!controller.visible || controller.fullScreen) return const SizedBox.expand();
              final t = controller.transform;
              final c = t.center(rect);
              return Stack(children: [
                Positioned(
                  left: c.dx - base.width / 2,
                  top: c.dy - base.height / 2,
                  width: base.width,
                  height: base.height,
                  child: Transform.rotate(
                    angle: t.rotation,
                    child: Transform.scale(
                      scale: t.scale,
                      child: Image.file(
                        File(reference.path),
                        key: const Key('referenceOverlayImage'),
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                        color: Color.fromRGBO(255, 255, 255, controller.opacity),
                        colorBlendMode: BlendMode.modulate,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
      );
    });
  }
}

/// Transparent gesture layer over the preview rect: drag to move, pinch to scale, two-finger
/// twist to rotate. Only active while the overlay accepts gestures (visible and unlocked), so
/// manipulating the overlay never reaches the camera's tap handling underneath.
class OverlayGestureLayer extends StatelessWidget {
  const OverlayGestureLayer({super.key, required this.controller});

  final OverlayController controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = constraints.biggest;
      return ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          if (!controller.acceptsGestures) return const SizedBox.expand();
          return GestureDetector(
            key: const Key('overlayGestureLayer'),
            behavior: HitTestBehavior.opaque,
            onScaleStart: (d) => controller.beginGesture(d.localFocalPoint),
            onScaleUpdate: (d) => controller.updateGesture(
              focalPoint: d.localFocalPoint,
              scale: d.scale,
              rotation: d.rotation,
              rectSize: size,
            ),
            onScaleEnd: (_) => controller.endGesture(),
          );
        },
      );
    });
  }
}

/// Full-screen view of the reference at full opacity, for studying the pose. Tap to close.
class ReferenceFullScreenView extends StatelessWidget {
  const ReferenceFullScreenView({super.key, required this.reference, required this.onClose});

  final ReferenceImage reference;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('referenceFullScreen'),
      onTap: onClose,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(fit: StackFit.expand, children: [
          InteractiveViewer(
            maxScale: 6,
            child: Image.file(File(reference.path), fit: BoxFit.contain, filterQuality: FilterQuality.medium),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              tooltip: 'Close reference',
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
          ),
        ]),
      ),
    );
  }
}
