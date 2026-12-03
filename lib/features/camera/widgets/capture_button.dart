import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// Large shutter button. Shows a busy ring while focus/exposure lock and capture run, and a thin
/// progress ring while earlier photos are still being written to the gallery.
class CaptureButton extends StatefulWidget {
  const CaptureButton({
    super.key,
    required this.enabled,
    required this.capturing,
    required this.saving,
    required this.onPressed,
  });

  final bool enabled;
  final bool capturing;
  final bool saving;
  final VoidCallback onPressed;

  static const double size = 78;

  @override
  State<CaptureButton> createState() => _CaptureButtonState();
}

class _CaptureButtonState extends State<CaptureButton> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (v != _pressed) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    final capturing = widget.capturing;
    final saving = widget.saving;
    const size = CaptureButton.size;
    return Semantics(
      button: true,
      enabled: enabled,
      label: 'Take photo',
      child: GestureDetector(
        onTap: enabled ? widget.onPressed : null,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        child: AnimatedScale(
          scale: _pressed ? 0.9 : 1,
          duration: const Duration(milliseconds: 90),
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: PoseCamColors.primary.withValues(alpha: enabled ? 1 : 0.4), width: 4),
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: capturing ? size - 26 : size - 16,
                  height: capturing ? size - 26 : size - 16,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: PoseCamColors.primary.withValues(alpha: enabled || capturing ? 1 : 0.35),
                  ),
                ),
                if (capturing || saving)
                  SizedBox(
                    width: size,
                    height: size,
                    child: CircularProgressIndicator(
                      strokeWidth: capturing ? 3 : 1.5,
                      color: capturing ? PoseCamColors.accent : PoseCamColors.secondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
