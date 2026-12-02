import 'dart:convert';
import 'dart:typed_data';

import 'package:posecam/features/gallery/gallery_service.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

class FakeGalleryService implements GalleryService {
  FakeGalleryService({List<GalleryItem>? items}) : items = items ?? [];

  List<GalleryItem> items;
  GalleryException? viewError;
  final calls = <String>[];

  static GalleryItem item(String name, {String mime = 'image/jpeg', int id = 1}) => GalleryItem(
        uri: 'content://media/external/images/media/$id',
        displayName: name,
        mimeType: mime,
        width: 4080,
        height: 3060,
        sizeBytes: 5000000,
        dateTakenMs: 0,
      );

  @override
  Future<List<GalleryItem>> list() async {
    calls.add('list');
    return items;
  }

  @override
  Future<Uint8List?> thumbnail(String uri, {int size = 256}) async {
    calls.add('thumbnail:$uri');
    return Uint8List.fromList(_png);
  }

  @override
  Future<void> view(String uri, {String mimeType = 'image/jpeg'}) async {
    calls.add('view:$uri');
    final e = viewError;
    if (e != null) throw e;
  }

  @override
  Future<void> openGalleryApp() async => calls.add('openGalleryApp');

  @override
  Future<bool> delete(String uri) async {
    calls.add('delete:$uri');
    items = items.where((i) => i.uri != uri).toList();
    return true;
  }
}
