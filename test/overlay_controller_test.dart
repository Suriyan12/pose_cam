import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/features/camera/overlay/overlay_controller.dart';

void main() {
  const rect = Size(400, 600);

  group('OverlayTransform', () {
    test('fittedSize contains the image inside the rect', () {
      // Landscape image in portrait rect: width-limited.
      expect(OverlayTransform.fittedSize(rect, 16 / 9), Size(400, 400 * 9 / 16));
      // Tall image: height-limited.
      expect(OverlayTransform.fittedSize(rect, 9 / 16), Size(600 * 9 / 16, 600));
      expect(OverlayTransform.fittedSize(Size.zero, 1), Size.zero);
    });

    test('center is relative to the rect, so it survives rect size changes', () {
      const t = OverlayTransform(offset: Offset(0.25, -0.1));
      expect(t.center(rect), const Offset(300, 240));
      expect(t.center(const Size(800, 1200)), const Offset(600, 480));
    });

    test('scale is clamped', () {
      expect(const OverlayTransform().copyWith(scale: 100).scale, OverlayTransform.maxScale);
      expect(const OverlayTransform().copyWith(scale: 0).scale, OverlayTransform.minScale);
    });
  });

  group('OverlayController', () {
    late OverlayController c;
    setUp(() => c = OverlayController());

    test('defaults: ~45% opacity, visible, unlocked, untransformed', () {
      expect(c.opacity, closeTo(0.45, 1e-9));
      expect(c.visible, isTrue);
      expect(c.locked, isFalse);
      expect(c.transform, const OverlayTransform());
      expect(c.acceptsGestures, isTrue);
    });

    test('opacity is clamped to 0..1 and notifies', () {
      var notified = 0;
      c.addListener(() => notified++);
      c.opacity = 1.7;
      expect(c.opacity, 1);
      c.opacity = -1;
      expect(c.opacity, 0);
      expect(notified, 2);
    });

    test('drag moves by a fraction of the rect', () {
      c.beginGesture(const Offset(100, 100));
      c.updateGesture(focalPoint: const Offset(200, 160), scale: 1, rotation: 0, rectSize: rect);
      c.endGesture();
      expect(c.transform.offset.dx, closeTo(0.25, 1e-9));
      expect(c.transform.offset.dy, closeTo(0.1, 1e-9));
    });

    test('pinch scales and twist rotates relative to gesture start', () {
      c.beginGesture(const Offset(200, 300));
      c.updateGesture(focalPoint: const Offset(200, 300), scale: 2, rotation: math.pi / 4, rectSize: rect);
      c.endGesture();
      c.beginGesture(const Offset(200, 300));
      c.updateGesture(focalPoint: const Offset(200, 300), scale: 1.5, rotation: math.pi / 4, rectSize: rect);
      c.endGesture();
      expect(c.transform.scale, closeTo(3, 1e-9));
      expect(c.transform.rotation, closeTo(math.pi / 2, 1e-9));
    });

    test('locked or hidden overlay ignores gestures', () {
      c.toggleLocked();
      c.beginGesture(Offset.zero);
      c.updateGesture(focalPoint: const Offset(100, 0), scale: 2, rotation: 1, rectSize: rect);
      expect(c.transform, const OverlayTransform());

      c
        ..toggleLocked()
        ..toggleVisible();
      expect(c.acceptsGestures, isFalse);
      c.beginGesture(Offset.zero);
      c.updateGesture(focalPoint: const Offset(100, 0), scale: 2, rotation: 1, rectSize: rect);
      expect(c.transform, const OverlayTransform());
    });

    test('full-screen view suspends gestures', () {
      c.fullScreen = true;
      expect(c.acceptsGestures, isFalse);
      c.fullScreen = false;
      expect(c.acceptsGestures, isTrue);
    });

    test('individual and full resets', () {
      c.beginGesture(Offset.zero);
      c.updateGesture(focalPoint: const Offset(40, 60), scale: 2, rotation: 0.5, rectSize: rect);
      c.endGesture();

      c.resetRotation();
      expect(c.transform.rotation, 0);
      expect(c.transform.scale, 2);
      c.resetScale();
      expect(c.transform.scale, 1);
      expect(c.transform.offset, isNot(Offset.zero));
      c.resetPosition();
      expect(c.transform, const OverlayTransform());

      c.beginGesture(Offset.zero);
      c.updateGesture(focalPoint: const Offset(40, 60), scale: 2, rotation: 0.5, rectSize: rect);
      c.resetAll();
      expect(c.transform, const OverlayTransform());
    });
  });
}
