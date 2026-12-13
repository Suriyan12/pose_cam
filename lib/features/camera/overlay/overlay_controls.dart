import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'overlay_controller.dart';

enum _ResetAction { position, scale, rotation, all }

/// Compact control row for the reference overlay.
class OverlayControls extends StatelessWidget {
  const OverlayControls({super.key, required this.controller, this.skeletonOn, this.onToggleSkeleton});

  final OverlayController controller;

  /// Pose skeleton toggle; shown only when pose match is on.
  final bool? skeletonOn;
  final VoidCallback? onToggleSkeleton;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return SizedBox(
          height: 48,
          child: Row(
            children: [
              IconButton(
                key: const Key('overlayVisibility'),
                tooltip: c.visible ? 'Hide reference' : 'Show reference',
                icon: Icon(c.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: c.toggleVisible,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    activeTrackColor: PoseCamColors.primary,
                    inactiveTrackColor: PoseCamColors.divider,
                    thumbColor: PoseCamColors.primary,
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    key: const Key('overlayOpacity'),
                    value: c.opacity,
                    onChanged: c.visible ? (v) => c.opacity = v : null,
                    semanticFormatterCallback: (v) => 'Reference opacity ${(v * 100).round()} percent',
                  ),
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '${(c.opacity * 100).round()}%',
                  key: const Key('overlayOpacityLabel'),
                  textAlign: TextAlign.end,
                  style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12),
                ),
              ),
              if (skeletonOn != null)
                IconButton(
                  key: const Key('poseSkeletonToggle'),
                  tooltip: skeletonOn! ? 'Hide pose skeleton' : 'Show pose skeleton',
                  icon: Icon(Icons.accessibility_new, color: skeletonOn! ? PoseCamColors.accent : null),
                  onPressed: onToggleSkeleton,
                ),
              IconButton(
                key: const Key('overlayLock'),
                tooltip: c.locked ? 'Unlock reference' : 'Lock reference',
                icon: Icon(
                  c.locked ? Icons.lock_outline : Icons.lock_open_outlined,
                  color: c.locked ? PoseCamColors.accent : null,
                ),
                onPressed: c.toggleLocked,
              ),
              PopupMenuButton<_ResetAction>(
                key: const Key('overlayReset'),
                tooltip: 'Reset reference',
                icon: const Icon(Icons.restart_alt),
                color: PoseCamColors.surface,
                onSelected: (a) => switch (a) {
                  _ResetAction.position => c.resetPosition(),
                  _ResetAction.scale => c.resetScale(),
                  _ResetAction.rotation => c.resetRotation(),
                  _ResetAction.all => c.resetAll(),
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: _ResetAction.position, child: Text('Reset position')),
                  PopupMenuItem(value: _ResetAction.scale, child: Text('Reset size')),
                  PopupMenuItem(value: _ResetAction.rotation, child: Text('Reset rotation')),
                  PopupMenuDivider(),
                  PopupMenuItem(value: _ResetAction.all, child: Text('Reset all')),
                ],
              ),
              IconButton(
                key: const Key('overlayFullScreen'),
                tooltip: 'View reference full screen',
                icon: const Icon(Icons.open_in_full),
                onPressed: () => c.fullScreen = true,
              ),
            ],
          ),
        );
      },
    );
  }
}
