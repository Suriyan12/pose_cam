import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'pose_controller.dart';
import 'pose_models.dart';

/// Colours for a 0..1 (or 0..100 / 100) agreement value.
abstract final class PoseColors {
  static const good = Color(0xFF30D158);
  static const close = PoseCamColors.accent;
  static const off = Color(0xFFFF6B5E);
  static const target = Color(0xCCFFFFFF);

  static Color forScore(double fraction) => fraction >= 0.85
      ? good
      : fraction >= 0.65
      ? close
      : off;
}

/// Live skeleton (coloured by how well each limb matches) over the reference skeleton (thin
/// white "target"). Drawn on screen only; it is never part of a saved photo.
class PoseSkeletonOverlay extends StatelessWidget {
  const PoseSkeletonOverlay({super.key, required this.controller});

  final PoseController controller;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            if (!controller.enabled || !controller.showSkeleton) return const SizedBox.expand();
            return CustomPaint(
              key: const Key('poseSkeleton'),
              size: Size.infinite,
              painter: _SkeletonPainter(
                reference: controller.placedReference(),
                live: controller.status == PoseMatchStatus.matching ? controller.placedLive() : null,
                boneScores: controller.match?.boneScores ?? const {},
                aspect: controller.previewAspect,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SkeletonPainter extends CustomPainter {
  _SkeletonPainter({required this.reference, required this.live, required this.boneScores, required this.aspect});

  final PlacedPose? reference;
  final PlacedPose? live;
  final Map<Bone, double> boneScores;
  final double aspect;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(PlacedPose p, int i) {
      final n = p.normalized(i, aspect);
      return Offset(n.dx * size.width, n.dy * size.height);
    }

    final ref = reference;
    if (ref != null) {
      final target = Paint()
        ..color = PoseColors.target
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (final b in Bone.values) {
        if (ref.has(b.from) && ref.has(b.to)) canvas.drawLine(at(ref, b.from), at(ref, b.to), target);
      }
    }
    final l = live;
    if (l != null) {
      final shadow = Paint()
        ..color = const Color(0x66000000)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      final bone = Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;
      for (final b in Bone.values) {
        if (!l.has(b.from) || !l.has(b.to)) continue;
        final a = at(l, b.from);
        final c = at(l, b.to);
        canvas.drawLine(a, c, shadow);
        final s = boneScores[b];
        bone.color = s == null ? PoseCamColors.secondary : PoseColors.forScore(s);
        canvas.drawLine(a, c, bone);
      }
      final joint = Paint()..color = PoseCamColors.primary;
      for (final j in Joint.tracked) {
        if (l.has(j)) canvas.drawCircle(at(l, j), 3, joint);
      }
    }
  }

  @override
  bool shouldRepaint(_SkeletonPainter old) =>
      old.reference != reference || old.live != live || old.boneScores != boneScores || old.aspect != aspect;
}

/// "87% match" pill, with a hint ("Step back") when placement is off. Works at any overlay
/// opacity, including 0% and hidden.
class PoseMatchBadge extends StatelessWidget {
  const PoseMatchBadge({super.key, required this.controller, this.onLockedTap});

  final PoseController controller;

  /// Called when the user taps the badge while pose match is locked.
  final VoidCallback? onLockedTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final status = controller.status;
        final score = controller.score;
        final (String text, Color color) = switch (status) {
          PoseMatchStatus.off || PoseMatchStatus.waitingForCamera => ('', PoseCamColors.secondary),
          PoseMatchStatus.loadingReference => ('Reading reference pose…', PoseCamColors.secondary),
          PoseMatchStatus.noReferencePose => ('No pose found in reference', PoseCamColors.secondary),
          PoseMatchStatus.referenceFailed => ('Pose match unavailable', PoseCamColors.secondary),
          PoseMatchStatus.noPerson => ('No person in view', PoseCamColors.secondary),
          PoseMatchStatus.locked => ('Unlock pose match', PoseCamColors.accent),
          PoseMatchStatus.matching => ('${score!.round()}% match', PoseColors.forScore(score / 100)),
        };
        if (text.isEmpty) return const SizedBox.shrink();
        final hint = status == PoseMatchStatus.matching ? controller.match?.hint : null;
        if (status == PoseMatchStatus.locked) {
          return Semantics(
            button: true,
            label: 'Unlock pose match',
            child: GestureDetector(
              key: const Key('poseUnlock'),
              onTap: onLockedTap,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: PoseCamColors.scrim,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: color),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.lock_open, size: 16, color: PoseCamColors.accent),
                      SizedBox(width: 6),
                      Text(
                        'Unlock pose match',
                        key: Key('poseMatchText'),
                        style: TextStyle(color: PoseCamColors.accent, fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return Semantics(
          liveRegion: false,
          label: hint == null ? 'Pose $text' : 'Pose $text. ${hint.label}',
          child: ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  key: const Key('poseMatchBadge'),
                  decoration: BoxDecoration(
                    color: PoseCamColors.scrim,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: 0.8)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.accessibility_new, size: 16, color: color),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            text,
                            key: const Key('poseMatchText'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: status == PoseMatchStatus.matching ? color : PoseCamColors.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: PoseCamColors.scrim, borderRadius: BorderRadius.circular(10)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        child: Text(
                          hint.label,
                          key: const Key('poseHint'),
                          style: const TextStyle(color: PoseCamColors.primary, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
