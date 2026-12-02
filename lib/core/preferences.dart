import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GridType {
  none('Off'),
  thirds('Rule of thirds'),
  crosshair('Center crosshair'),
  centerGrid('Center grid'),
  golden('Golden ratio');

  const GridType(this.label);
  final String label;

  static GridType fromName(String? n) => GridType.values.firstWhere((e) => e.name == n, orElse: () => GridType.none);
}

/// Small set of user preferences kept on the device (no cloud, no database).
class AppPreferences extends ChangeNotifier {
  AppPreferences._(this._prefs);

  /// In-memory preferences for tests.
  AppPreferences.memory() : _prefs = null;

  static Future<AppPreferences> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return AppPreferences._(prefs).._read();
    } on Exception catch (e) {
      debugPrint('preferences unavailable, using defaults: $e');
      return AppPreferences.memory();
    }
  }

  static const timerChoices = [0, 3, 10];

  final SharedPreferences? _prefs;
  GridType _grid = GridType.none;
  int _timerSeconds = 0;
  bool _raw = false;

  GridType get grid => _grid;
  int get timerSeconds => _timerSeconds;

  /// Save a DNG next to each JPEG (only offered on cameras with RAW support).
  bool get raw => _raw;

  set raw(bool value) {
    if (value == _raw) return;
    _raw = value;
    _prefs?.setBool('raw', value);
    notifyListeners();
  }

  void _read() {
    _grid = GridType.fromName(_prefs?.getString('grid'));
    final t = _prefs?.getInt('timerSeconds') ?? 0;
    _timerSeconds = timerChoices.contains(t) ? t : 0;
    _raw = _prefs?.getBool('raw') ?? false;
  }

  set grid(GridType value) {
    if (value == _grid) return;
    _grid = value;
    _prefs?.setString('grid', value.name);
    notifyListeners();
  }

  set timerSeconds(int value) {
    if (!timerChoices.contains(value) || value == _timerSeconds) return;
    _timerSeconds = value;
    _prefs?.setInt('timerSeconds', value);
    notifyListeners();
  }
}
