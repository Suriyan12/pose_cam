import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'ad_service.dart';
import 'billing_service.dart';
import 'entitlements.dart';

/// App-wide free/Pro state and ads. Screens read it with [Monetization.of].
///
/// Without a scope (widget tests, previews) everything is unlocked and no ads are shown.
class Monetization extends InheritedWidget {
  const Monetization({
    super.key,
    required this.entitlements,
    required this.ads,
    this.billing = const NoBillingService(),
    required super.child,
  });

  final Entitlements entitlements;
  final AdService ads;
  final BillingService billing;

  static BillingService billingOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<Monetization>()?.billing ?? const NoBillingService();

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
  bool updateShouldNotify(Monetization old) =>
      old.entitlements != entitlements || old.ads != ads || old.billing != billing;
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

/// "PoseCam Pro" sheet: what Pro includes, the plans and prices from Google Play, restore and
/// manage.
Future<void> showProSheet(BuildContext context, {String? reason}) {
  final (entitlements, _) = Monetization.read(context);
  final billing = Monetization.billingOf(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: PoseCamColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ProSheet(
      entitlements: entitlements,
      billing: billing,
      reason: reason,
      onMessage: (m) => messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(m))),
    ),
  );
}

class ProSheet extends StatefulWidget {
  const ProSheet({super.key, required this.entitlements, required this.billing, this.reason, this.onMessage});

  final Entitlements entitlements;
  final BillingService billing;
  final String? reason;

  /// Shows a message after the sheet closes (e.g. "Welcome to PoseCam Pro").
  final void Function(String message)? onMessage;

  static const features = [
    'No ads',
    'Unlimited pose match with skeleton and hints',
    'Manual ISO, shutter and focus',
    'RAW (DNG) photos',
    'Unlimited recent references',
  ];

  @override
  State<ProSheet> createState() => _ProSheetState();
}

class _ProSheetState extends State<ProSheet> {
  ProPlans? _plans;
  bool _busy = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    if (!widget.entitlements.isPro) _load();
  }

  Future<void> _load() async {
    final plans = await widget.billing.plans();
    if (mounted) setState(() => _plans = plans);
  }

  Future<void> _buy(ProPlan plan) async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final result = await widget.billing.buy(plan);
    if (!mounted) return;
    switch (result.outcome) {
      case PurchaseOutcome.purchased:
        Navigator.of(context).pop();
        widget.onMessage?.call('Welcome to PoseCam Pro. Ads are gone and everything is unlocked.');
        return;
      case PurchaseOutcome.pending:
        _status = 'Payment pending. Pro turns on as soon as Google Play confirms it.';
      case PurchaseOutcome.cancelled:
        _status = null;
      case PurchaseOutcome.failed:
        _status = result.message ?? 'The purchase failed.';
    }
    setState(() => _busy = false);
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final active = await widget.billing.restore();
    if (!mounted) return;
    if (active == true) {
      Navigator.of(context).pop();
      widget.onMessage?.call('PoseCam Pro restored.');
      return;
    }
    setState(() {
      _busy = false;
      _status = active == false
          ? 'No PoseCam Pro subscription found for the Google account on this phone.'
          : 'Couldn\'t reach Google Play. Check your connection and try again.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final pro = widget.entitlements.isPro;
    return SafeArea(
      child: SingleChildScrollView(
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
                Flexible(
                  child: Text(
                    pro ? 'PoseCam Pro is active' : 'PoseCam Pro',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            if (widget.reason != null && !pro) ...[
              const SizedBox(height: PoseCamSpace.s),
              Text(widget.reason!, style: PoseCamText.caption),
            ],
            const SizedBox(height: PoseCamSpace.m),
            for (final line in ProSheet.features)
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
            if (pro) ..._manage() else ..._offer(),
            if (_status != null) ...[
              const SizedBox(height: PoseCamSpace.s),
              Text(_status!, key: const Key('proStatus'), style: PoseCamText.caption),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _manage() => [
    if (widget.entitlements.purchasedPro)
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          key: const Key('proManage'),
          onPressed: widget.billing.manageSubscription,
          child: const Text('Manage subscription in Google Play'),
        ),
      )
    else
      const Text('Simulated for testing (developer build).', style: PoseCamText.caption),
  ];

  List<Widget> _offer() {
    final plans = _plans;
    if (plans == null) {
      return const [
        Center(
          child: Padding(padding: EdgeInsets.all(PoseCamSpace.m), child: CircularProgressIndicator()),
        ),
      ];
    }
    return [
      if (plans.plans.isEmpty)
        Text(plans.problem ?? 'PoseCam Pro isn\'t available right now.', key: const Key('proProblem'))
      else ...[
        for (final (i, plan) in plans.plans.reversed.indexed) ...[
          if (i > 0) const SizedBox(height: PoseCamSpace.s),
          _planButton(plan, primary: i == 0),
        ],
        const SizedBox(height: PoseCamSpace.s),
        const Text(
          'Renews automatically until you cancel. Cancel anytime in Google Play > Payments & subscriptions; '
          'Pro stays on until the end of the paid period.',
          style: PoseCamText.caption,
        ),
      ],
      const SizedBox(height: PoseCamSpace.xs),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          key: const Key('proRestore'),
          onPressed: _busy ? null : _restore,
          child: const Text('Restore purchase'),
        ),
      ),
    ];
  }

  Widget _planButton(ProPlan plan, {required bool primary}) {
    final title = '${plan.price} / ${plan.period}';
    final subtitle = [plan.intro, plan.saving].whereType<String>().join(' · ');
    final child = Padding(
      padding: const EdgeInsets.symmetric(vertical: PoseCamSpace.s),
      child: Column(
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (subtitle.isNotEmpty) Text(subtitle, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
    final key = ValueKey('proPlan_${plan.basePlanId}');
    final onPressed = _busy ? null : () => _buy(plan);
    return SizedBox(
      width: double.infinity,
      child: primary
          ? FilledButton(key: key, onPressed: onPressed, child: child)
          : OutlinedButton(key: key, onPressed: onPressed, child: child),
    );
  }
}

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
