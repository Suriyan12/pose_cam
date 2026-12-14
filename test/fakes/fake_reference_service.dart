import 'dart:convert';
import 'dart:io';

import 'package:posecam/features/reference/reference_service.dart';

/// 1×1 PNG so Image.file has a real, decodable file in widget tests.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Creates a real image file and returns a reference describing it with the given logical size
/// (the overlay lays out from the reported width/height, like the native store's output).
ReferenceImage testReference(Directory dir, {String name = 'ref.png', int width = 3000, int height = 2000}) {
  final file = File('${dir.path}/$name')..writeAsBytesSync(_png);
  return ReferenceImage(path: file.path, width: width, height: height);
}

class FakeReferenceService implements ReferenceService {
  FakeReferenceService({this.recentList = const []});

  List<ReferenceImage> recentList;
  ReferenceImage? nextPick;
  ReferenceException? pickError;
  final calls = <String>[];

  @override
  Future<ReferenceImage?> pick() async {
    calls.add('pick');
    final e = pickError;
    if (e != null) throw e;
    return nextPick;
  }

  @override
  Future<List<ReferenceImage>> recent() async {
    calls.add('recent');
    return recentList;
  }

  @override
  Future<void> delete(ReferenceImage ref) async {
    calls.add('delete:${ref.path}');
    recentList = recentList.where((r) => r != ref).toList();
  }

  @override
  Future<void> markUsed(ReferenceImage ref) async => calls.add('markUsed:${ref.path}');
}
