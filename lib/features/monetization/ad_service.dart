import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Ad unit IDs. Google's sample IDs (test ads only) unless real ones are passed at build time:
/// `--dart-define=POSECAM_AD_BANNER=... --dart-define=POSECAM_AD_INTERSTITIAL=...
/// --dart-define=POSECAM_AD_REWARDED=...`. Debug builds always use the sample IDs: viewing or
/// clicking your own live ads can get the AdMob account banned.
abstract final class AdUnits {
  static const _banner = String.fromEnvironment('POSECAM_AD_BANNER');
  static const _interstitial = String.fromEnvironment('POSECAM_AD_INTERSTITIAL');
  static const _rewarded = String.fromEnvironment('POSECAM_AD_REWARDED');

  static const sampleBanner = 'ca-app-pub-3940256099942544/9214589741';
  static const sampleInterstitial = 'ca-app-pub-3940256099942544/1033173712';
  static const sampleRewarded = 'ca-app-pub-3940256099942544/5224354917';

  static String _pick(String real, String sample) => kReleaseMode && real.isNotEmpty ? real : sample;

  static String get banner => _pick(_banner, sampleBanner);
  static String get interstitial => _pick(_interstitial, sampleInterstitial);
  static String get rewarded => _pick(_rewarded, sampleRewarded);

  static bool get usingSampleIds =>
      banner == sampleBanner || interstitial == sampleInterstitial || rewarded == sampleRewarded;
}

/// Where a banner is shown. Never on the camera screen.
enum BannerPlacement { home, gallery }

/// Ads for the free version. Implementations: [GoogleAdService] (AdMob) and [NoAdService]
/// (Pro users, tests).
abstract class AdService {
  /// Gathers consent where the law requires it (Google's consent form), then starts the SDK.
  Future<void> initialize();

  /// Ads may be requested (consent gathered or not required, SDK started).
  ValueListenable<bool> get ready;

  /// A privacy-options entry point must be offered (e.g. users in the EEA/UK).
  bool get privacyOptionsRequired;

  Future<void> showPrivacyOptions();

  /// Banner for [placement], sized to the screen width; empty when ads aren't ready.
  Widget banner(BannerPlacement placement);

  /// Shows a rewarded ad. Completes with true when the user watched it to the end.
  /// False when no ad could be shown (offline, none available) or the user closed it early.
  Future<bool> showRewarded();

  /// The user left the camera screen. Shows a full-screen ad if they took a photo during the
  /// visit and none was shown in the last [interstitialGap].
  Future<void> onLeftCamera({required bool tookPhoto});

  static const interstitialGap = Duration(minutes: 3);
}

class NoAdService implements AdService {
  const NoAdService();

  static final _notReady = ValueNotifier(false);

  @override
  Future<void> initialize() async {}

  @override
  ValueListenable<bool> get ready => _notReady;

  @override
  bool get privacyOptionsRequired => false;

  @override
  Future<void> showPrivacyOptions() async {}

  @override
  Widget banner(BannerPlacement placement) => const SizedBox.shrink();

  @override
  Future<bool> showRewarded() async => false;

  @override
  Future<void> onLeftCamera({required bool tookPhoto}) async {}
}

/// Interstitial frequency rule, separate so it can be tested without the SDK.
class InterstitialPacer {
  InterstitialPacer({DateTime Function()? clock, this.gap = AdService.interstitialGap})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration gap;
  DateTime? _lastShown;

  bool shouldShow({required bool tookPhoto}) {
    if (!tookPhoto) return false;
    final last = _lastShown;
    return last == null || _clock().difference(last) >= gap;
  }

  void shown() => _lastShown = _clock();
}

class GoogleAdService implements AdService {
  GoogleAdService({InterstitialPacer? pacer}) : _pacer = pacer ?? InterstitialPacer();

  final InterstitialPacer _pacer;
  final _ready = ValueNotifier(false);
  bool _started = false;
  bool _privacyRequired = false;
  InterstitialAd? _interstitial;
  RewardedAd? _rewarded;
  bool _loadingInterstitial = false;
  bool _loadingRewarded = false;

  @override
  ValueListenable<bool> get ready => _ready;

  @override
  bool get privacyOptionsRequired => _privacyRequired;

  @override
  Future<void> initialize() async {
    if (_started) return;
    _started = true;
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => ConsentForm.loadAndShowConsentFormIfRequired((error) {
        if (error != null) debugPrint('consent form: ${error.message}');
        if (!done.isCompleted) done.complete();
      }),
      (error) {
        // Offline or not configured: use any consent gathered in an earlier session.
        debugPrint('consent update failed: ${error.message}');
        if (!done.isCompleted) done.complete();
      },
    );
    await done.future;
    _privacyRequired =
        await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() ==
        PrivacyOptionsRequirementStatus.required;
    if (!await ConsentInformation.instance.canRequestAds()) return;
    await MobileAds.instance.initialize();
    _ready.value = true;
    _loadInterstitial();
    _loadRewarded();
  }

  @override
  Future<void> showPrivacyOptions() async {
    await ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) debugPrint('privacy options: ${error.message}');
    });
    // Consent may have been withdrawn or given.
    final can = await ConsentInformation.instance.canRequestAds();
    if (can && !_ready.value) {
      await MobileAds.instance.initialize();
      _loadInterstitial();
      _loadRewarded();
    }
    _ready.value = can;
  }

  @override
  Widget banner(BannerPlacement placement) => _BannerSlot(service: this, key: ValueKey('banner_${placement.name}'));

  void _loadInterstitial() {
    if (!_ready.value || _interstitial != null || _loadingInterstitial) return;
    _loadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: AdUnits.interstitial,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingInterstitial = false;
          _interstitial = ad;
        },
        onAdFailedToLoad: (e) {
          _loadingInterstitial = false;
          debugPrint('interstitial failed to load: ${e.message}');
        },
      ),
    );
  }

  void _loadRewarded() {
    if (!_ready.value || _rewarded != null || _loadingRewarded) return;
    _loadingRewarded = true;
    RewardedAd.load(
      adUnitId: AdUnits.rewarded,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _loadingRewarded = false;
          _rewarded = ad;
        },
        onAdFailedToLoad: (e) {
          _loadingRewarded = false;
          debugPrint('rewarded failed to load: ${e.message}');
        },
      ),
    );
  }

  @override
  Future<void> onLeftCamera({required bool tookPhoto}) async {
    final ad = _interstitial;
    if (ad == null || !_pacer.shouldShow(tookPhoto: tookPhoto)) return;
    _interstitial = null;
    final closed = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        closed.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, e) {
        ad.dispose();
        closed.complete();
      },
    );
    _pacer.shown();
    await ad.show();
    await closed.future;
    _loadInterstitial();
  }

  @override
  Future<bool> showRewarded() async {
    var ad = _rewarded;
    if (ad == null) {
      _loadRewarded();
      // Give a just-requested ad a moment to arrive.
      for (var i = 0; i < 20 && _rewarded == null && _loadingRewarded; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      ad = _rewarded;
      if (ad == null) return false;
    }
    _rewarded = null;
    var earned = false;
    final closed = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        closed.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, e) {
        ad.dispose();
        closed.complete();
      },
    );
    await ad.show(onUserEarnedReward: (_, _) => earned = true);
    await closed.future;
    _loadRewarded();
    return earned;
  }
}

class _BannerSlot extends StatefulWidget {
  const _BannerSlot({super.key, required this.service});

  final GoogleAdService service;

  @override
  State<_BannerSlot> createState() => _BannerSlotState();
}

class _BannerSlotState extends State<_BannerSlot> {
  BannerAd? _ad;
  bool _loaded = false;
  int? _width;

  @override
  void initState() {
    super.initState();
    widget.service.ready.addListener(_onReady);
  }

  void _onReady() => setState(() {});

  Future<void> _load(int width) async {
    if (_width == width) return;
    _width = width;
    final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || size == null) return;
    final old = _ad;
    _ad = BannerAd(
      adUnitId: AdUnits.banner,
      size: size,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, e) {
          debugPrint('banner failed to load: ${e.message}');
          ad.dispose();
          if (mounted) setState(() => _ad = null);
        },
      ),
    )..load();
    _loaded = false;
    await old?.dispose();
  }

  @override
  void dispose() {
    widget.service.ready.removeListener(_onReady);
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.service.ready.value) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.truncate()
            : MediaQuery.sizeOf(context).width.truncate();
        _load(width);
        final ad = _ad;
        if (ad == null || !_loaded) return const SizedBox.shrink();
        return SizedBox(
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        );
      },
    );
  }
}
