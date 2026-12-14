import 'package:posecam/features/monetization/billing_service.dart';
import 'package:posecam/features/monetization/entitlements.dart';

/// Google Play stand-in: fixed plans, scripted purchase results and subscription state.
class FakeBillingService implements BillingService {
  FakeBillingService({
    this.plansResult = const ProPlans([
      ProPlan(id: 'monthly/base', basePlanId: 'monthly', price: '₹149.00', period: 'month', monthlyMicros: 149000000),
      ProPlan(
        id: 'yearly/trial',
        basePlanId: 'yearly',
        price: '₹999.00',
        period: 'year',
        monthlyMicros: 83250000,
        intro: '7 days free',
        saving: 'Save 44%',
      ),
    ]),
    this.buyResult = const PurchaseResult(PurchaseOutcome.purchased),
    this.subscribed,
  });

  ProPlans plansResult;
  PurchaseResult buyResult;

  /// What Play reports for restore: true/false, or null = can't reach Play.
  bool? subscribed;
  Entitlements? _entitlements;
  final bought = <String>[];
  int manageOpened = 0;

  @override
  Future<void> start(Entitlements entitlements) async {
    _entitlements = entitlements;
    await restore();
  }

  @override
  Future<ProPlans> plans() async => plansResult;

  @override
  Future<PurchaseResult> buy(ProPlan plan) async {
    bought.add(plan.basePlanId);
    if (buyResult.outcome == PurchaseOutcome.purchased) _entitlements?.purchasedPro = true;
    return buyResult;
  }

  @override
  Future<bool?> restore() async {
    final s = subscribed;
    if (s != null) _entitlements?.purchasedPro = s;
    return s;
  }

  @override
  Future<void> manageSubscription() async => manageOpened++;
}
