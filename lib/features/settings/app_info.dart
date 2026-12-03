import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

@immutable
class AppInfo {
  const AppInfo({
    required this.versionName,
    required this.versionCode,
    required this.androidSdk,
    required this.permissions,
  });

  factory AppInfo.fromMap(Map<Object?, Object?> m) => AppInfo(
    versionName: m['versionName'] as String? ?? '?',
    versionCode: (m['versionCode'] as num?)?.toInt() ?? 0,
    androidSdk: (m['androidSdk'] as num?)?.toInt() ?? 0,
    permissions: [for (final p in (m['permissions'] as List? ?? const [])) p as String],
  );

  final String versionName;
  final int versionCode;
  final int androidSdk;

  /// Android permissions declared by the installed app (read from the package manager).
  final List<String> permissions;
}

/// Version and permission info of the installed build (`posecam/app`). Local only.
class AppInfoService {
  const AppInfoService([this._channel = const MethodChannel('posecam/app')]);

  final MethodChannel _channel;

  Future<AppInfo?> load() async {
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>('info');
      return m == null ? null : AppInfo.fromMap(m);
    } on PlatformException catch (e) {
      debugPrint('app info unavailable: $e');
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
