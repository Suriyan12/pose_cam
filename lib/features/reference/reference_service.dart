import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A reference photo stored privately by PoseCam (upright, long edge ≤ 2560 px).
@immutable
class ReferenceImage {
  const ReferenceImage({required this.path, required this.width, required this.height, this.modifiedMs = 0});

  factory ReferenceImage.fromMap(Map<Object?, Object?> m) => ReferenceImage(
        path: m['path'] as String,
        width: (m['width'] as num).toInt(),
        height: (m['height'] as num).toInt(),
        modifiedMs: (m['modifiedMs'] as num?)?.toInt() ?? 0,
      );

  final String path;
  final int width;
  final int height;
  final int modifiedMs;

  double get aspectRatio => width / height;

  @override
  bool operator ==(Object other) => other is ReferenceImage && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

class ReferenceException implements Exception {
  const ReferenceException(this.code, [this.details]);

  final String code;
  final String? details;

  String get userMessage => switch (code) {
        'unsupportedImage' => 'This file is not a supported image. Choose a JPEG or PNG photo.',
        'imageTooLarge' => 'This image is too large to load on this device.',
        'unreadableImage' => 'The selected image could not be opened.',
        'pickerUnavailable' => 'No photo picker is available on this device.',
        'saveFailed' => 'The reference photo could not be stored. Check free storage space.',
        _ => 'The reference photo could not be loaded.',
      };

  @override
  String toString() => 'ReferenceException($code${details == null ? '' : ': $details'})';
}

/// Reference photo selection and the local recent-references list (`posecam/reference`).
class ReferenceService {
  ReferenceService({this._channel = const MethodChannel('posecam/reference')});

  final MethodChannel _channel;

  /// Opens the system photo picker. Returns null if the user cancels.
  Future<ReferenceImage?> pick() async {
    final m = await _invoke<Map<Object?, Object?>>('pick');
    return m == null ? null : ReferenceImage.fromMap(m);
  }

  /// Recent references, newest first.
  Future<List<ReferenceImage>> recent() async {
    final list = await _invoke<List<Object?>>('list');
    return [for (final m in list ?? const []) ReferenceImage.fromMap(m as Map<Object?, Object?>)];
  }

  Future<void> delete(ReferenceImage ref) => _invoke<bool>('delete', {'path': ref.path});

  /// Moves [ref] to the front of the recent list.
  Future<void> markUsed(ReferenceImage ref) => _invoke<void>('touch', {'path': ref.path});

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw ReferenceException(e.code, e.message);
    } on MissingPluginException catch (e) {
      throw ReferenceException('unknown', e.message);
    }
  }
}
