import 'package:flutter/material.dart';

import '../../../core/preferences.dart';
import '../../../core/theme/app_theme.dart';
import '../camera_models.dart';

/// Composition guide drawn over the preview rect. Display only.
class CompositionGrid extends StatelessWidget {
  const CompositionGrid({super.key, required this.type});

  final GridType type;

  @override
  Widget build(BuildContext context) {
    if (type == GridType.none) return const SizedBox.expand();
    return IgnorePointer(
      child: CustomPaint(key: ValueKey('grid_${type.name}'), painter: _GridPainter(type), size: Size.infinite),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.type);

  final GridType type;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    void v(double f) => canvas.drawLine(Offset(size.width * f, 0), Offset(size.width * f, size.height), p);
    void h(double f) => canvas.drawLine(Offset(0, size.height * f), Offset(size.width, size.height * f), p);
    switch (type) {
      case GridType.thirds:
        for (final f in [1 / 3, 2 / 3]) {
          v(f);
          h(f);
        }
      case GridType.golden:
        const g = 0.381966; // 1 - 1/phi
        for (final f in [g, 1 - g]) {
          v(f);
          h(f);
        }
      case GridType.centerGrid:
        for (final f in [0.25, 0.5, 0.75]) {
          v(f);
          h(f);
        }
      case GridType.crosshair:
        final c = size.center(Offset.zero);
        const arm = 18.0;
        canvas.drawLine(c - const Offset(arm, 0), c + const Offset(arm, 0), p..strokeWidth = 1.5);
        canvas.drawLine(c - const Offset(0, arm), c + const Offset(0, arm), p);
      case GridType.none:
        break;
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.type != type;
}

/// Focus/metering square at the tapped point. White while focusing, accent when locked, red if
/// the camera reports it could not focus.
class FocusIndicator extends StatelessWidget {
  const FocusIndicator({super.key, required this.point, required this.exposure, required this.locked});

  /// Normalized (0..1) point inside the preview rect.
  final Offset point;
  final LiveExposure? exposure;
  final bool locked;

  static const double size = 64;

  @override
  Widget build(BuildContext context) {
    final color = exposure?.focusFailed == true
        ? PoseCamColors.error
        : (locked || exposure?.focusLocked == true)
        ? PoseCamColors.accent
        : PoseCamColors.primary;
    return LayoutBuilder(
      builder: (context, c) {
        final x = (point.dx * c.maxWidth).clamp(size / 2, c.maxWidth - size / 2);
        final y = (point.dy * c.maxHeight).clamp(size / 2, c.maxHeight - size / 2);
        return Stack(
          children: [
            Positioned(
              left: x - size / 2,
              top: y - size / 2,
              child: IgnorePointer(
                child: Column(
                  children: [
                    AnimatedContainer(
                      key: const Key('focusIndicator'),
                      duration: const Duration(milliseconds: 150),
                      width: size,
                      height: size,
                      decoration: BoxDecoration(border: Border.all(color: color, width: 1.5)),
                    ),
                    if (locked)
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        color: PoseCamColors.accent,
                        child: const Text(
                          'AE/AF LOCK',
                          style: TextStyle(
                            color: Colors.black,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class CountdownOverlay extends StatelessWidget {
  const CountdownOverlay({super.key, required this.seconds});

  final int seconds;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: Text(
        '$seconds',
        key: const Key('countdown'),
        style: TextStyle(
          fontSize: 96,
          fontWeight: FontWeight.w200,
          color: Colors.white,
          shadows: [Shadow(blurRadius: 12, color: Colors.black.withValues(alpha: 0.6))],
        ),
      ),
    ),
  );
}
