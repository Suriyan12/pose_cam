import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'ad_service.dart';
import 'entitlements.dart';

/// App-wide free/Pro state and ads. Screens read it with [Monetization.of].
///
/// Without a scope (widget tests, previews) everything is unlocked and no ads are shown.
class Monetization extends InheritedWidget {
  const Monetization({super.key, required this.entitlements, required this.ads, required super.child});

  final Entitlements entitlements;
  final AdService ads;

  static final _unlocked = (Entitlements.unlocked(), const NoAdService());

  static (Entitlements, AdService) of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<Monetization>();
    if (scope == null) return _unlocked;
    // Pro users never see or load ads.
    return (scope.entitlements, scope.entitlements.showsAds ? scope.ads : const NoAdService());
  }

  /// Like [of] without registering a dependency (usable in initState and callbacks).
  static (Entitlements, AdService) read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<Monetization>();
    if (scope == null) return _unlocked;
    return (scope.entitlements, _AdsWhenFree(scope.entitlements, scope.ads));
  }

  @override
  bool updateShouldNotify(Monetization old) => old.entitlements != entitlements || old.ads != ads;
}

/// Banner for [placement] when the user sees ads; rebuilds when Pro changes.
class AdBanner extends StatelessWidget {
  const AdBanner({super.key, required this.placement});

  final BannerPlacement placement;

  @override
  Widget build(BuildContext context) {
    final (entitlements, _) = Monetization.of(context);
    return ListenableBuilder(
      listenable: entitlements,
      builder: (context, _) {
        final (e, ads) = Monetization.of(context);
        if (!e.showsAds) return const SizedBox.shrink();
        return Center(heightFactor: 1, child: ads.banner(placement));
      },
    );
  }
}

/// "PoseCam Pro" sheet. Purchasing arrives in Phase 13; until then it explains what Pro
/// includes.
Future<void> showProSheet(BuildContext context, {String? reason}) => showModalBottomSheet<void>(
  context: context,
  backgroundColor: PoseCamColors.surface,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: Padding(
      key: const Key('proSheet'),
      padding: const EdgeInsets.fromLTRB(PoseCamSpace.l, 0, PoseCamSpace.l, PoseCamSpace.l),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.workspace_premium, color: PoseCamColors.accent),
              const SizedBox(width: PoseCamSpace.s),
              Text('PoseCam Pro', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          if (reason != null) ...[const SizedBox(height: PoseCamSpace.s), Text(reason, style: PoseCamText.caption)],
          const SizedBox(height: PoseCamSpace.m),
          for (final line in const [
            'No ads',
            'Unlimited pose match with skeleton and hints',
            'Manual ISO, shutter and focus',
            'RAW (DNG) photos',
            'Unlimited recent references',
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  const Icon(Icons.check, size: 18, color: PoseCamColors.accent),
                  const SizedBox(width: PoseCamSpace.s),
                  Expanded(child: Text(line)),
                ],
              ),
            ),
          const SizedBox(height: PoseCamSpace.m),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('proSubscribe'),
              onPressed: null,
              child: const Text('Subscriptions coming soon'),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Forwards to [ads] only while the user is on the free version (Pro can start mid-visit).
class _AdsWhenFree implements AdService {
  _AdsWhenFree(this.entitlements, this.ads);

  final Entitlements entitlements;
  final AdService ads;
  AdService get _current => entitlements.showsAds ? ads : const NoAdService();

  @override
  Future<void> initialize() => _current.initialize();
  @override
  ValueListenable<bool> get ready => _current.ready;
  @override
  bool get privacyOptionsRequired => ads.privacyOptionsRequired;
  @override
  Future<void> showPrivacyOptions() => ads.showPrivacyOptions();
  @override
  Widget banner(BannerPlacement placement) => _current.banner(placement);
  @override
  Future<bool> showRewarded() => _current.showRewarded();
  @override
  Future<void> onLeftCamera({required bool tookPhoto}) => _current.onLeftCamera(tookPhoto: tookPhoto);
}
