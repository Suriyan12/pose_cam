import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:url_launcher/url_launcher.dart';

import 'entitlements.dart';

/// The PoseCam Pro subscription as configured in Play Console: one subscription product with a
/// base plan per billing period (e.g. `monthly`, `yearly`). Prices, currencies and country
/// pricing come from Play.
abstract final class ProProduct {
  static const id = 'posecam_pro';
  static const packageName = 'com.posecam.app';

  static Uri get manageUrl =>
      Uri.parse('https://play.google.com/store/account/subscriptions?sku=$id&package=$packageName');
}

/// One way to buy Pro (a base plan, with the best offer Play says the user is eligible for).
class ProPlan {
  const ProPlan({
    required this.id,
    required this.basePlanId,
    required this.price,
    required this.period,
    required this.monthlyMicros,
    this.intro,
    this.saving,
    this.native,
  });

  final String id;
  final String basePlanId;

  /// Recurring price as Play formats it for the user's country, e.g. "₹1,299.00".
  final String price;

  /// "month", "year", "3 months", ...
  final String period;

  /// Recurring price per month, in micros of the plan's currency (to compare plans).
  final int monthlyMicros;

  /// Free trial or introductory price, e.g. "7 days free" or "₹99.00 for the first month".
  final String? intro;

  /// Saving against the most expensive plan per month, e.g. "Save 40%".
  final String? saving;

  /// The store's product object (opaque outside the billing service).
  final Object? native;

  ProPlan copyWith({String? saving}) => ProPlan(
    id: id,
    basePlanId: basePlanId,
    price: price,
    period: period,
    monthlyMicros: monthlyMicros,
    intro: intro,
    saving: saving,
    native: native,
  );
}

/// Plans to show, or why none can be shown.
class ProPlans {
  const ProPlans(this.plans, {this.problem});

  final List<ProPlan> plans;
  final String? problem;
}

enum PurchaseOutcome { purchased, pending, cancelled, failed }

class PurchaseResult {
  const PurchaseResult(this.outcome, [this.message]);

  final PurchaseOutcome outcome;
  final String? message;
}

/// Buying and checking the Pro subscription.
abstract class BillingService {
  /// Connects to the store and brings [Entitlements] in line with the user's active
  /// subscription. Never revokes Pro when the store can't be reached.
  Future<void> start(Entitlements entitlements);

  Future<ProPlans> plans();

  /// Starts the store's purchase flow; completes when the store reports the result.
  Future<PurchaseResult> buy(ProPlan plan);

  /// Asks the store again. true = active subscription, false = none, null = couldn't check.
  Future<bool?> restore();

  Future<void> manageSubscription();
}

/// No store (widget tests and devices without Google Play).
class NoBillingService implements BillingService {
  const NoBillingService();

  @override
  Future<void> start(Entitlements entitlements) async {}

  @override
  Future<ProPlans> plans() async => const ProPlans([], problem: _noPlay);

  @override
  Future<PurchaseResult> buy(ProPlan plan) async => const PurchaseResult(PurchaseOutcome.failed, _noPlay);

  @override
  Future<bool?> restore() async => null;

  @override
  Future<void> manageSubscription() async {}
}

const _noPlay =
    'Google Play isn\'t available on this device. Subscriptions need the Play Store app '
    'signed in with a Google account.';

/// Plans from Play's offers: one per base plan, keeping the offer with the lowest first payment
/// (Play only returns offers the user is eligible for, e.g. a trial only once).
@visibleForTesting
List<ProPlan> plansFromOffers(List<PlayOffer> offers) {
  final best = <String, PlayOffer>{};
  for (final o in offers) {
    if (o.phases.isEmpty) continue;
    final current = best[o.basePlanId];
    if (current == null || o.phases.first.priceMicros < current.phases.first.priceMicros) best[o.basePlanId] = o;
  }
  final plans = [
    for (final o in best.values)
      if (_months(o.phases.last.period) case final months?)
        ProPlan(
          id: '${o.basePlanId}/${o.offerId ?? 'base'}',
          basePlanId: o.basePlanId,
          price: o.phases.last.formattedPrice,
          period: _periodLabel(o.phases.last.period),
          monthlyMicros: (o.phases.last.priceMicros / months).round(),
          intro: _intro(o.phases),
          native: o.native,
        ),
  ]..sort((a, b) => _monthsOf(a).compareTo(_monthsOf(b)));
  if (plans.length < 2) return plans;
  final highest = plans.map((p) => p.monthlyMicros).reduce((a, b) => a > b ? a : b);
  return [
    for (final p in plans)
      if (highest > 0 && p.monthlyMicros < highest)
        switch (((1 - p.monthlyMicros / highest) * 100).floor()) {
          final pct when pct >= 5 => p.copyWith(saving: 'Save $pct%'),
          _ => p,
        }
      else
        p,
  ];
}

double _monthsOf(ProPlan p) => _periodMonths[p.period] ?? 99;

const _periodMonths = {'week': 0.25, 'month': 1.0, '3 months': 3.0, '6 months': 6.0, 'year': 12.0};

/// ISO 8601 period (P1W, P1M, P3M, P6M, P1Y) → months.
double? _months(String iso) {
  final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
  if (m == null) return null;
  final n = int.parse(m[1]!);
  return switch (m[2]) {
    'D' => n / 30,
    'W' => n / 4.345,
    'M' => n.toDouble(),
    _ => n * 12.0,
  };
}

String _periodLabel(String iso) => switch (iso) {
  'P1W' => 'week',
  'P1M' => 'month',
  'P3M' => '3 months',
  'P6M' => '6 months',
  'P1Y' => 'year',
  _ => _duration(iso),
};

String _duration(String iso) {
  final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
  if (m == null) return iso;
  final n = int.parse(m[1]!);
  final unit = switch (m[2]) {
    'D' => 'day',
    'W' => 'week',
    'M' => 'month',
    _ => 'year',
  };
  return '$n $unit${n == 1 ? '' : 's'}';
}

String? _intro(List<PlayPhase> phases) {
  if (phases.length < 2) return null;
  final first = phases.first;
  final total = _durationTimes(first.period, first.cycles);
  if (first.priceMicros == 0) return '$total free';
  final firstWord = first.cycles <= 1 ? 'the first ${_periodLabel(first.period)}' : 'the first $total';
  return '${first.formattedPrice} for $firstWord';
}

String _durationTimes(String iso, int cycles) {
  final m = RegExp(r'^P(\d+)([DWMY])$').firstMatch(iso);
  if (m == null || cycles <= 1) return _duration(iso);
  return _duration('P${int.parse(m[1]!) * cycles}${m[2]}');
}

/// Store-independent view of a Play subscription offer (lets the plan logic be unit tested).
class PlayOffer {
  const PlayOffer({required this.basePlanId, this.offerId, required this.phases, this.native});

  final String basePlanId;
  final String? offerId;
  final List<PlayPhase> phases;
  final Object? native;
}

class PlayPhase {
  const PlayPhase({required this.period, required this.priceMicros, required this.formattedPrice, this.cycles = 0});

  final String period;
  final int priceMicros;
  final String formattedPrice;

  /// Number of billing cycles (0 = recurs until cancelled).
  final int cycles;
}

class GooglePlayBillingService implements BillingService {
  GooglePlayBillingService({InAppPurchase? iap}) : _iap = iap ?? InAppPurchase.instance;

  final InAppPurchase _iap;
  Entitlements? _entitlements;
  StreamSubscription<List<PurchaseDetails>>? _purchases;
  AppLifecycleListener? _lifecycle;
  Completer<PurchaseResult>? _buying;
  DateTime _lastCheck = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  Future<void> start(Entitlements entitlements) async {
    if (_entitlements != null) return;
    _entitlements = entitlements;
    _purchases = _iap.purchaseStream.listen(_onPurchases, onError: (Object e) => debugPrint('purchase stream: $e'));
    // A subscription can end (cancelled, refunded, payment failed) while the app is in the
    // background: check again on resume, at most every 10 minutes.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (DateTime.now().difference(_lastCheck) > const Duration(minutes: 10)) restore();
      },
    );
    await restore();
  }

  @override
  Future<bool?> restore() async {
    _lastCheck = DateTime.now();
    try {
      if (!await _iap.isAvailable()) return null;
      final addition = _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final response = await addition.queryPastPurchases();
      if (response.error != null) {
        debugPrint('past purchases: ${response.error!.message}');
        return null;
      }
      var active = false;
      for (final p in response.pastPurchases) {
        if (p.productID != ProProduct.id) continue;
        if (p.billingClientPurchase.purchaseState == PurchaseStateWrapper.purchased) {
          active = true;
          // Play refunds purchases that aren't acknowledged within 3 days.
          if (p.pendingCompletePurchase) await _iap.completePurchase(p);
        }
      }
      _entitlements?.purchasedPro = active;
      return active;
    } on Exception catch (e) {
      debugPrint('restore failed: $e');
      return null;
    }
  }

  @override
  Future<ProPlans> plans() async {
    try {
      if (!await _iap.isAvailable()) return const ProPlans([], problem: _noPlay);
      final response = await _iap.queryProductDetails({ProProduct.id});
      if (response.error != null) {
        return ProPlans([], problem: 'Couldn\'t reach Google Play (${response.error!.message}). Try again later.');
      }
      final offers = <PlayOffer>[];
      for (final d in response.productDetails.whereType<GooglePlayProductDetails>()) {
        final index = d.subscriptionIndex;
        final all = d.productDetails.subscriptionOfferDetails;
        if (index == null || all == null) continue;
        final o = all[index];
        offers.add(
          PlayOffer(
            basePlanId: o.basePlanId,
            offerId: o.offerId,
            native: d,
            phases: [
              for (final ph in o.pricingPhases)
                PlayPhase(
                  period: ph.billingPeriod,
                  priceMicros: ph.priceAmountMicros,
                  formattedPrice: ph.formattedPrice,
                  cycles: ph.billingCycleCount,
                ),
            ],
          ),
        );
      }
      final plans = plansFromOffers(offers);
      if (plans.isEmpty) return const ProPlans([], problem: 'PoseCam Pro isn\'t on sale yet. Please check back soon.');
      return ProPlans(plans);
    } on Exception catch (e) {
      return ProPlans([], problem: 'Couldn\'t reach Google Play ($e). Try again later.');
    }
  }

  @override
  Future<PurchaseResult> buy(ProPlan plan) async {
    final details = plan.native;
    if (details is! GooglePlayProductDetails) {
      return const PurchaseResult(PurchaseOutcome.failed, 'This plan can\'t be bought here.');
    }
    if (_buying != null) return const PurchaseResult(PurchaseOutcome.failed, 'A purchase is already in progress.');
    final done = _buying = Completer<PurchaseResult>();
    try {
      final started = await _iap.buyNonConsumable(purchaseParam: GooglePlayPurchaseParam(productDetails: details));
      if (!started) {
        _buying = null;
        return const PurchaseResult(PurchaseOutcome.failed, 'Google Play couldn\'t start the purchase.');
      }
    } on Exception catch (e) {
      _buying = null;
      return PurchaseResult(PurchaseOutcome.failed, 'Google Play couldn\'t start the purchase ($e).');
    }
    return done.future;
  }

  Future<void> _onPurchases(List<PurchaseDetails> updates) async {
    for (final p in updates) {
      final result = switch (p.status) {
        PurchaseStatus.purchased || PurchaseStatus.restored => const PurchaseResult(PurchaseOutcome.purchased),
        PurchaseStatus.pending => const PurchaseResult(PurchaseOutcome.pending),
        PurchaseStatus.canceled => const PurchaseResult(PurchaseOutcome.cancelled),
        PurchaseStatus.error => PurchaseResult(PurchaseOutcome.failed, p.error?.message ?? 'The purchase failed.'),
      };
      if (p.productID == ProProduct.id && result.outcome == PurchaseOutcome.purchased) {
        _entitlements?.purchasedPro = true;
      }
      if (p.pendingCompletePurchase) {
        try {
          await _iap.completePurchase(p);
        } on Exception catch (e) {
          debugPrint('acknowledge failed: $e');
        }
      }
      final waiting = _buying;
      if (waiting != null && p.productID == ProProduct.id) {
        _buying = null;
        waiting.complete(result);
      }
    }
  }

  @override
  Future<void> manageSubscription() async {
    await launchUrl(ProProduct.manageUrl, mode: LaunchMode.externalApplication);
  }

  void dispose() {
    _purchases?.cancel();
    _lifecycle?.dispose();
  }
}
