import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../monetization/ad_service.dart';
import '../monetization/monetization.dart';

import '../../core/theme/app_theme.dart';
import 'gallery_service.dart';

/// Photos taken with PoseCam (this install), newest first. Tap opens the system viewer.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key, this.service});

  final GalleryService? service;

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late final GalleryService _service = widget.service ?? GalleryService();
  List<GalleryItem>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await _service.list();
      if (mounted) setState(() => _items = items);
    } on GalleryException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
  }

  Future<void> _open(GalleryItem item) async {
    try {
      await _service.view(item.uri, mimeType: item.mimeType);
    } on GalleryException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  Future<void> _openGalleryApp() async {
    try {
      await _service.openGalleryApp();
    } on GalleryException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  Future<void> _delete(GalleryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete photo?'),
        content: Text('${item.displayName} will be permanently deleted from your device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            key: const Key('confirmDeletePhoto'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.delete(item.uri);
    } on GalleryException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      bottomNavigationBar: const SafeArea(top: false, child: AdBanner(placement: BannerPlacement.gallery)),
      appBar: AppBar(
        title: const Text('PoseCam photos'),
        actions: [
          IconButton(
            key: const Key('openGalleryApp'),
            tooltip: 'Open in Gallery app',
            icon: const Icon(Icons.open_in_new),
            onPressed: _openGalleryApp,
          ),
        ],
      ),
      body: switch ((items, _error)) {
        (_, final String error) => Center(child: Text(error)),
        (null, _) => const Center(child: CircularProgressIndicator()),
        (final List<GalleryItem> list, _) when list.isEmpty => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'No photos taken with this installation of PoseCam yet.\n\n'
                  'Photos are saved to Pictures/PoseCam. Photos from before a reinstall are still there, '
                  'but Android only lets PoseCam list the photos it created since it was installed.',
                  key: Key('galleryEmpty'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: PoseCamColors.secondary, height: 1.4),
                ),
                const SizedBox(height: 20),
                OutlinedButton(onPressed: _openGalleryApp, child: const Text('Open Gallery app')),
              ],
            ),
          ),
        ),
        (final List<GalleryItem> list, _) => GridView.builder(
          key: const Key('galleryGrid'),
          padding: const EdgeInsets.all(2),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
          ),
          itemCount: list.length,
          itemBuilder: (context, i) {
            final item = list[i];
            return GestureDetector(
              key: ValueKey('gallery_${item.displayName}'),
              onTap: () => _open(item),
              onLongPress: () => _delete(item),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MediaThumbnail(service: _service, uri: item.uri),
                  if (item.isRaw)
                    const Positioned(
                      right: 4,
                      bottom: 4,
                      child: ColoredBox(
                        color: Colors.black54,
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          child: Text('DNG', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      },
    );
  }
}

/// Thumbnail of a MediaStore image, generated natively (never decodes the full photo in Dart).
class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail({super.key, required this.service, required this.uri, this.size = 256});

  final GalleryService service;
  final String uri;
  final int size;

  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  Future<Uint8List?>? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.service.thumbnail(widget.uri, size: widget.size);
  }

  @override
  void didUpdateWidget(MediaThumbnail old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri) _bytes = widget.service.thumbnail(widget.uri, size: widget.size);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snap) {
      final data = snap.data;
      if (data == null) {
        return ColoredBox(
          color: PoseCamColors.surface,
          child: snap.connectionState == ConnectionState.done
              ? const Icon(Icons.image_outlined, color: PoseCamColors.secondary)
              : const SizedBox.shrink(),
        );
      }
      return Image.memory(data, fit: BoxFit.cover, gaplessPlayback: true);
    },
  );
}
