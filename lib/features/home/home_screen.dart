import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../camera/camera_screen.dart';
import '../camera/camera_service.dart';
import '../gallery/gallery_screen.dart';
import '../reference/reference_preview_screen.dart';
import '../reference/reference_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.referenceService, this.cameraService});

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
        builder: (_) => CameraScreen(reference: ref, service: widget.cameraService),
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
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.camera_outlined, size: 40, color: PoseCamColors.primary),
              const SizedBox(height: 20),
              Text('PoseCam', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.5)),
              const SizedBox(height: 8),
              Text(
                'Recreate any photo. Overlay a reference image on the live camera, '
                'match the pose and framing, and capture at full sensor quality.',
                style: text.bodyLarge?.copyWith(color: PoseCamColors.secondary, height: 1.4),
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                key: const Key('openGallery'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: PoseCamColors.primary),
                onPressed: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GalleryScreen())),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Your PoseCam photos'),
              ),
              const Spacer(),
              if (_recent.isNotEmpty) ...[
                Text('Recent references', style: text.labelLarge?.copyWith(color: PoseCamColors.secondary)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    key: const Key('recentReferences'),
                    scrollDirection: Axis.horizontal,
                    itemCount: _recent.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (context, i) {
                      final ref = _recent[i];
                      return GestureDetector(
                        key: ValueKey('recent_${ref.path}'),
                        onTap: () => _previewAndShoot(ref),
                        onLongPress: () => _confirmDelete(ref),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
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
                      );
                    },
                  ),
                ),
                const SizedBox(height: 28),
              ],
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
              const SizedBox(height: 8),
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
      ),
    );
  }
}
