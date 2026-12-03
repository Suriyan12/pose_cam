import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Where and how the reference image is drawn inside the preview rect.
///
/// The transform is resolution-independent: [offset] is a fraction of the preview rect size and
/// [scale] is relative to the image fitted (contain) inside the rect. So the overlay stays on
/// the same part of the frame when the preview rect changes (aspect switch, camera switch).
@immutable
class OverlayTransform {
  const OverlayTransform({this.offset = Offset.zero, this.scale = 1, this.rotation = 0});

  final Offset offset;
  final double scale;

  /// Radians, clockwise.
  final double rotation;

  static const minScale = 0.1;
  static const maxScale = 10.0;

  OverlayTransform copyWith({Offset? offset, double? scale, double? rotation}) => OverlayTransform(
    offset: offset ?? this.offset,
    scale: (scale ?? this.scale).clamp(minScale, maxScale),
    rotation: rotation ?? this.rotation,
  );

  /// Image size (before [scale]) when fitted inside [rect]: the overlay's base layout box.
  static Size fittedSize(Size rect, double imageAspect) {
    if (rect.isEmpty || imageAspect <= 0) return Size.zero;
    final rectAspect = rect.width / rect.height;
    return imageAspect > rectAspect
        ? Size(rect.width, rect.width / imageAspect)
        : Size(rect.height * imageAspect, rect.height);
  }

  /// Center of the overlay inside a rect of [rect] size (local coordinates).
  Offset center(Size rect) =>
      Offset(rect.width / 2 + offset.dx * rect.width, rect.height / 2 + offset.dy * rect.height);

  @override
  bool operator ==(Object other) =>
      other is OverlayTransform && other.offset == offset && other.scale == scale && other.rotation == rotation;

  @override
  int get hashCode => Object.hash(offset, scale, rotation);

  @override
  String toString() =>
      'OverlayTransform(offset: $offset, scale: ${scale.toStringAsFixed(3)}, rotation: ${(rotation * 180 / math.pi).toStringAsFixed(1)}°)';
}

/// State of the reference overlay. Independent of the camera: nothing here ever reaches the
/// capture pipeline.
class OverlayController extends ChangeNotifier {
  OverlayController({double opacity = defaultOpacity}) : _opacity = opacity.clamp(0.0, 1.0);

  static const defaultOpacity = 0.45;

  double _opacity;
  OverlayTransform _transform = const OverlayTransform();
  bool _visible = true;
  bool _locked = false;
  bool _fullScreen = false;

  // Gesture baseline.
  OverlayTransform? _gestureStart;
  Offset _gestureFocalStart = Offset.zero;

  double get opacity => _opacity;
  OverlayTransform get transform => _transform;
  bool get visible => _visible;
  bool get locked => _locked;

  /// Showing the reference full-screen at full opacity (to study it), over the preview.
  bool get fullScreen => _fullScreen;

  /// Gestures move the overlay only when it is visible and unlocked.
  bool get acceptsGestures => _visible && !_locked && !_fullScreen;

  set opacity(double value) {
    final v = value.clamp(0.0, 1.0);
    if (v == _opacity) return;
    _opacity = v;
    notifyListeners();
  }

  void toggleVisible() {
    _visible = !_visible;
    notifyListeners();
  }

  void toggleLocked() {
    _locked = !_locked;
    notifyListeners();
  }

  set fullScreen(bool value) {
    if (value == _fullScreen) return;
    _fullScreen = value;
    notifyListeners();
  }

  void resetPosition() => _set(_transform.copyWith(offset: Offset.zero));
  void resetScale() => _set(_transform.copyWith(scale: 1));
  void resetRotation() => _set(_transform.copyWith(rotation: 0));
  void resetAll() => _set(const OverlayTransform());

  // ------------------------------------------------------------------ gestures

  void beginGesture(Offset focalPoint) {
    if (!acceptsGestures) return;
    _gestureStart = _transform;
    _gestureFocalStart = focalPoint;
  }

  /// [scale] and [rotation] are cumulative since [beginGesture] (as reported by
  /// ScaleUpdateDetails); [rectSize] is the preview rect the overlay lives in.
  void updateGesture({
    required Offset focalPoint,
    required double scale,
    required double rotation,
    required Size rectSize,
  }) {
    final start = _gestureStart;
    if (start == null || !acceptsGestures || rectSize.isEmpty) return;
    final delta = focalPoint - _gestureFocalStart;
    _set(
      start.copyWith(
        offset: start.offset + Offset(delta.dx / rectSize.width, delta.dy / rectSize.height),
        scale: start.scale * scale,
        rotation: start.rotation + rotation,
      ),
    );
  }

  void endGesture() => _gestureStart = null;

  void _set(OverlayTransform t) {
    if (t == _transform) return;
    _transform = t;
    notifyListeners();
  }
}
