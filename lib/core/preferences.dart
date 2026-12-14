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
  /// Starts with defaults; call [init] to load the stored values. The UI does not wait for it:
  /// listeners are notified once the stored values arrive.
  AppPreferences();

  /// In-memory preferences for tests (never touches device storage).
  AppPreferences.memory() : _storageDisabled = true;

  bool _storageDisabled = false;
  bool _loaded = false;

  /// Loads stored values from device storage and notifies listeners.
  Future<void> init() async {
    if (_storageDisabled || _loaded) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      _read();
      _loaded = true;
      notifyListeners();
    } on Exception catch (e) {
      debugPrint('preferences unavailable, using defaults: $e');
    }
  }

  static const timerChoices = [0, 3, 10];

  SharedPreferences? _prefs;
  GridType _grid = GridType.none;
  int _timerSeconds = 0;
  bool _raw = false;
  bool _poseMatch = true;
  bool _poseSkeleton = true;

  /// Live pose match (score and skeleton) when a reference is loaded.
  bool get poseMatch => _poseMatch;

  set poseMatch(bool value) {
    if (value == _poseMatch) return;
    _poseMatch = value;
    _prefs?.setBool('poseMatch', value);
    notifyListeners();
  }

  /// Draw the live and reference skeletons over the preview.
  bool get poseSkeleton => _poseSkeleton;

  set poseSkeleton(bool value) {
    if (value == _poseSkeleton) return;
    _poseSkeleton = value;
    _prefs?.setBool('poseSkeleton', value);
    notifyListeners();
  }

  double _defaultOpacity = defaultOverlayOpacity;

  /// Overlay opacity a new reference starts with (0..1).
  static const defaultOverlayOpacity = 0.45;
  double get defaultOpacity => _defaultOpacity;

  set defaultOpacity(double value) {
    final v = value.clamp(0.0, 1.0);
    if (v == _defaultOpacity) return;
    _defaultOpacity = v;
    _prefs?.setDouble('defaultOpacity', v);
    notifyListeners();
  }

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
    _poseMatch = _prefs?.getBool('poseMatch') ?? true;
    _poseSkeleton = _prefs?.getBool('poseSkeleton') ?? true;
    _defaultOpacity = (_prefs?.getDouble('defaultOpacity') ?? defaultOverlayOpacity).clamp(0.0, 1.0);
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
