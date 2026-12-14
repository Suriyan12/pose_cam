import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the user may use: free (with ads and limits) or Pro (Google Play subscription).
///
/// Free users get [freePoseSessionsPerDay] pose-match sessions a day (a session = one camera
/// visit where pose match starts). Watching a rewarded ad unlocks pose match for
/// [rewardUnlock]. Pro removes ads and every limit.
class Entitlements extends ChangeNotifier {
  Entitlements({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// In-memory, for tests (never touches device storage).
  Entitlements.memory({DateTime Function()? clock, this._pro = false})
    : _clock = clock ?? DateTime.now,
      _storageDisabled = true;

  /// Everything unlocked and no ads: used where no monetization scope is installed (tests,
  /// previews).
  factory Entitlements.unlocked() => Entitlements.memory(pro: true);

  static const freePoseSessionsPerDay = 3;
  static const rewardUnlock = Duration(hours: 1);

  /// Free users keep this many recent references visible.
  static const freeRecentReferences = 5;

  final DateTime Function() _clock;
  bool _storageDisabled = false;
  SharedPreferences? _prefs;

  bool _pro = false;
  bool _simulatedPro = false;
  String _sessionsDay = '';
  int _sessionsUsed = 0;
  DateTime? _unlockedUntil;

  Future<void> init() async {
    if (_storageDisabled) return;
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      _pro = p.getBool('ent.pro') ?? false;
      _simulatedPro = kDebugMode && (p.getBool('ent.simulatedPro') ?? false);
      _sessionsDay = p.getString('ent.poseDay') ?? '';
      _sessionsUsed = p.getInt('ent.poseUsed') ?? 0;
      final until = p.getInt('ent.poseUnlockedUntil');
      _unlockedUntil = until == null ? null : DateTime.fromMillisecondsSinceEpoch(until);
      notifyListeners();
    } on Exception catch (e) {
      debugPrint('entitlements storage unavailable: $e');
    }
  }

  bool get isPro => _pro || _simulatedPro;

  /// An active PoseCam Pro subscription, as last confirmed by Google Play (cached so Pro works
  /// offline; re-checked at every start).
  bool get purchasedPro => _pro;

  set purchasedPro(bool value) {
    if (value == _pro) return;
    _pro = value;
    _prefs?.setBool('ent.pro', value);
    notifyListeners();
  }

  /// Developer switch ("Simulate Pro", debug builds only); ignored in release builds.
  bool get simulatedPro => _simulatedPro;

  set simulatedPro(bool value) {
    if (value == _simulatedPro) return;
    _simulatedPro = value;
    _prefs?.setBool('ent.simulatedPro', value);
    notifyListeners();
  }

  bool get showsAds => !isPro;

  /// Manual ISO, shutter and focus distance.
  bool get manualControls => isPro;

  /// RAW (DNG) capture.
  bool get raw => isPro;

  /// Pose match is unlimited right now (Pro, or a rewarded unlock still running).
  bool get poseUnlimited => isPro || (_unlockedUntil?.isAfter(_clock()) ?? false);

  DateTime? get poseUnlockedUntil => poseUnlimited && !isPro ? _unlockedUntil : null;

  int get poseSessionsLeft {
    if (poseUnlimited) return freePoseSessionsPerDay;
    final used = _sessionsDay == _today ? _sessionsUsed : 0;
    return (freePoseSessionsPerDay - used).clamp(0, freePoseSessionsPerDay);
  }

  /// Starts a pose-match session if allowed (uses one of today's free sessions unless
  /// unlimited). Returns false when today's free sessions are used up.
  bool tryStartPoseSession() {
    if (poseUnlimited) return true;
    final today = _today;
    if (_sessionsDay != today) {
      _sessionsDay = today;
      _sessionsUsed = 0;
    }
    if (_sessionsUsed >= freePoseSessionsPerDay) return false;
    _sessionsUsed++;
    _prefs?.setString('ent.poseDay', _sessionsDay);
    _prefs?.setInt('ent.poseUsed', _sessionsUsed);
    notifyListeners();
    return true;
  }

  /// A rewarded ad was watched to the end.
  void grantPoseUnlock() {
    _unlockedUntil = _clock().add(rewardUnlock);
    _prefs?.setInt('ent.poseUnlockedUntil', _unlockedUntil!.millisecondsSinceEpoch);
    notifyListeners();
  }

  String get _today {
    final d = _clock();
    return '${d.year}-${d.month}-${d.day}';
  }
}
