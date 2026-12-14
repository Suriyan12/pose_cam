import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/preferences.dart';
import '../monetization/ad_service.dart';
import '../monetization/entitlements.dart';
import '../monetization/monetization.dart';
import '../../core/theme/app_theme.dart';
import '../camera/camera_screen.dart';
import '../camera/camera_service.dart';
import '../gallery/gallery_screen.dart';
import '../reference/reference_preview_screen.dart';
import '../reference/reference_service.dart';
import '../settings/settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.preferences, this.referenceService, this.cameraService});

  final AppPreferences preferences;

  /// Injected in tests.
  final ReferenceService? referenceService;
  final CameraService? cameraService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final ReferenceService _references = widget.referenceService ?? ReferenceService();
  List<ReferenceImage> _recent = const [];
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    try {
      final recent = await _references.recent();
      if (mounted) setState(() => _recent = recent);
    } on ReferenceException catch (e) {
      debugPrint('loading recent references failed: $e');
    }
  }

  void _showError(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _pick() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      final ref = await _references.pick();
      if (ref != null && mounted) await _previewAndShoot(ref);
    } on ReferenceException catch (e) {
      debugPrint('$e');
      if (mounted) _showError(e.userMessage);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    await _loadRecent();
  }

  Future<void> _previewAndShoot(ReferenceImage ref) async {
    final confirmed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => ReferencePreviewScreen(reference: ref)));
    if (confirmed != true || !mounted) return;
    try {
      await _references.markUsed(ref);
    } on ReferenceException catch (e) {
      debugPrint('markUsed failed: $e');
    }
    if (!mounted) return;
    await _openCamera(ref);
  }

  Future<void> _openCamera(ReferenceImage? ref) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CameraScreen(reference: ref, service: widget.cameraService, preferences: widget.preferences),
      ),
    );
    await _loadRecent();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(preferences: widget.preferences, referenceService: widget.referenceService),
      ),
    );
    await _loadRecent();
  }

  Future<void> _confirmDelete(ReferenceImage ref) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove reference?'),
        content: const Text(
          'It is removed from PoseCam’s recent list. The original photo in your gallery is not affected.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('confirmDelete'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (delete != true) return;
    try {
      await _references.delete(ref);
    } on ReferenceException catch (e) {
      if (mounted) _showError(e.userMessage);
    }
    await _loadRecent();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (entitlements, _) = Monetization.of(context);
    return Scaffold(
      bottomNavigationBar: const SafeArea(top: false, child: AdBanner(placement: BannerPlacement.home)),
      body: SafeArea(
        // Fills the screen with the actions pinned to the bottom; scrolls instead of overflowing
        // on short screens.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(PoseCamSpace.l, PoseCamSpace.s, PoseCamSpace.s, PoseCamSpace.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const _Mark(),
                        const Spacer(),
                        IconButton(
                          key: const Key('openGallery'),
                          tooltip: 'Your PoseCam photos',
                          icon: const Icon(Icons.photo_library_outlined),
                          onPressed: () => Navigator.of(
                            context,
                          ).push(MaterialPageRoute<void>(builder: (_) => const GalleryScreen())),
                        ),
                        IconButton(
                          key: const Key('openSettings'),
                          tooltip: 'Settings',
                          icon: const Icon(Icons.settings_outlined),
                          onPressed: _openSettings,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: PoseCamSpace.m),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: PoseCamSpace.xl),
                          Text('PoseCam', style: text.headlineMedium),
                          const SizedBox(height: PoseCamSpace.s),
                          Text(
                            'Recreate any photo. Overlay a reference image on the live camera, '
                            'match the pose and framing, and capture at full sensor quality.',
                            style: text.bodyLarge?.copyWith(color: PoseCamColors.secondary, height: 1.4),
                          ),
                          const SizedBox(height: PoseCamSpace.xl),
                          const _Step(
                            icon: Icons.photo_outlined,
                            title: 'Pick a reference',
                            body: 'Any photo from your gallery.',
                          ),
                          const _Step(
                            icon: Icons.layers_outlined,
                            title: 'Match the pose',
                            body: 'Adjust the see-through overlay over the live camera.',
                          ),
                          const _Step(
                            icon: Icons.camera_outlined,
                            title: 'Capture',
                            body: 'A full-resolution photo. The overlay is never saved.',
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (_recent.isNotEmpty)
                      ...() {
                        final shown = entitlements.isPro
                            ? _recent
                            : _recent.take(Entitlements.freeRecentReferences).toList();
                        final hidden = _recent.length - shown.length;
                        return [
                          Text('RECENT REFERENCES', style: PoseCamText.label),
                          const SizedBox(height: PoseCamSpace.s + 4),
                          SizedBox(
                            height: 96,
                            child: ListView.separated(
                              key: const Key('recentReferences'),
                              scrollDirection: Axis.horizontal,
                              itemCount: shown.length + (hidden > 0 ? 1 : 0),
                              separatorBuilder: (_, _) => const SizedBox(width: 10),
                              itemBuilder: (context, i) {
                                if (i == shown.length) {
                                  return SizedBox(
                                    width: 72,
                                    child: OutlinedButton(
                                      key: const Key('moreRecentsPro'),
                                      style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                                      onPressed: () => showProSheet(
                                        context,
                                        reason:
                                            'The free version shows your ${Entitlements.freeRecentReferences} most recent '
                                            'references. Pro keeps all of them.',
                                      ),
                                      child: Text('+$hidden\nPro', textAlign: TextAlign.center),
                                    ),
                                  );
                                }
                                final ref = shown[i];
                                return Semantics(
                                  button: true,
                                  label: 'Use recent reference ${i + 1}',
                                  child: GestureDetector(
                                    key: ValueKey('recent_${ref.path}'),
                                    onTap: () => _previewAndShoot(ref),
                                    onLongPress: () => _confirmDelete(ref),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.file(
                                        File(ref.path),
                                        width: 96 * ref.aspectRatio.clamp(0.5, 1.5),
                                        height: 96,
                                        fit: BoxFit.cover,
                                        cacheHeight: 288, // decode small thumbnails only
                                        errorBuilder: (_, _, _) =>
                                            const ColoredBox(color: PoseCamColors.surface, child: SizedBox(width: 72)),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: PoseCamSpace.l),
                        ];
                      }(),
                    Padding(
                      padding: const EdgeInsets.only(right: PoseCamSpace.m),
                      child: Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: FilledButton.icon(
                              key: const Key('selectReference'),
                              onPressed: _picking ? null : _pick,
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('Select reference photo'),
                            ),
                          ),
                          const SizedBox(height: PoseCamSpace.s),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: TextButton(
                              key: const Key('openCamera'),
                              onPressed: () => _openCamera(null),
                              child: const Text('Open camera without reference'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// PoseCam mark: a lens ring around a subject, with the amber reference outline.
class _Mark extends StatelessWidget {
  const _Mark();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'PoseCam',
    child: SizedBox(width: 40, height: 40, child: CustomPaint(painter: _MarkPainter())),
  );
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 60; // artwork designed on a 60-unit canvas centred at 30,30
    canvas.scale(s);
    final white = Paint()..color = PoseCamColors.primary;
    final ring = Paint()
      ..color = PoseCamColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4;
    final amber = Paint()
      ..color = PoseCamColors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(const Offset(39, 13.5), 5, amber);
    canvas.drawPath(
      Path()
        ..moveTo(31, 39)
        ..cubicTo(31, 28, 34, 22, 39, 22)
        ..cubicTo(44, 22, 47, 28, 47, 39),
      amber,
    );
    canvas.drawCircle(const Offset(29, 19.5), 5.5, white);
    canvas.drawPath(
      Path()
        ..moveTo(20, 47)
        ..cubicTo(20, 34.5, 23.5, 28, 29, 28)
        ..cubicTo(34.5, 28, 38, 34.5, 38, 47)
        ..close(),
      white,
    );
    canvas.drawCircle(const Offset(30, 30), 27, ring);
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => false;
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: PoseCamSpace.m),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: PoseCamColors.secondary),
        const SizedBox(width: PoseCamSpace.m - 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(body, style: PoseCamText.caption),
            ],
          ),
        ),
      ],
    ),
  );
}
