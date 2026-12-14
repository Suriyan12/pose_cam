import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/monetization/billing_service.dart';
import 'package:posecam/features/monetization/entitlements.dart';
import 'package:posecam/features/monetization/monetization.dart';
import 'package:posecam/features/settings/settings_screen.dart';

import 'fakes/fake_ad_service.dart';
import 'fakes/fake_billing_service.dart';
import 'fakes/fake_reference_service.dart';

PlayPhase phase(String period, int rupees, {int cycles = 0}) =>
    PlayPhase(period: period, priceMicros: rupees * 1000000, formattedPrice: '₹$rupees.00', cycles: cycles);

void main() {
  group('plans from Play offers', () {
    test('one plan per base plan, monthly first, with saving and trial text', () {
      final plans = plansFromOffers([
        PlayOffer(basePlanId: 'yearly', phases: [phase('P1Y', 999)]),
        PlayOffer(basePlanId: 'yearly', offerId: 'trial', phases: [phase('P1W', 0, cycles: 1), phase('P1Y', 999)]),
        PlayOffer(basePlanId: 'monthly', phases: [phase('P1M', 149)]),
      ]);
      expect(plans.map((p) => p.id), ['monthly/base', 'yearly/trial']);
      expect(plans[0].price, '₹149.00');
      expect(plans[0].period, 'month');
      expect(plans[0].saving, isNull);
      expect(plans[1].period, 'year');
      expect(plans[1].intro, '1 week free');
      expect(plans[1].saving, 'Save 44%'); // 999/12 = 83.25 vs 149
    });

    test('introductory price over several cycles', () {
      final plans = plansFromOffers([
        PlayOffer(basePlanId: 'monthly', offerId: 'intro', phases: [phase('P1M', 49, cycles: 3), phase('P1M', 149)]),
      ]);
      expect(plans.single.intro, '₹49.00 for the first 3 months');
    });

    test('no offers → no plans', () => expect(plansFromOffers([]), isEmpty));
  });

  group('Pro sheet', () {
    Future<void> pump(WidgetTester tester, Entitlements e, FakeBillingService billing) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await billing.start(e);
      await tester.pumpWidget(
        Monetization(
          entitlements: e,
          ads: FakeAdService(),
          billing: billing,
          child: MaterialApp(
            theme: PoseCamTheme.dark(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    key: const Key('open'),
                    onPressed: () => showProSheet(context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
    }

    testWidgets('shows Play prices; buying turns Pro on and closes the sheet', (tester) async {
      final e = Entitlements.memory();
      final billing = FakeBillingService();
      await pump(tester, e, billing);
      expect(find.text('₹999.00 / year'), findsOneWidget);
      expect(find.text('7 days free · Save 44%'), findsOneWidget);
      expect(find.text('₹149.00 / month'), findsOneWidget);
      expect(find.textContaining('Renews automatically'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('proPlan_yearly')));
      await tester.pumpAndSettle();
      expect(billing.bought, ['yearly']);
      expect(e.isPro && e.purchasedPro, isTrue);
      expect(find.byKey(const Key('proSheet')), findsNothing);
      expect(find.textContaining('Welcome to PoseCam Pro'), findsOneWidget);
    });

    testWidgets('pending payment: stays free and says so', (tester) async {
      final e = Entitlements.memory();
      await pump(tester, e, FakeBillingService(buyResult: const PurchaseResult(PurchaseOutcome.pending)));
      await tester.tap(find.byKey(const ValueKey('proPlan_monthly')));
      await tester.pumpAndSettle();
      expect(e.isPro, isFalse);
      expect(find.textContaining('Payment pending'), findsOneWidget);
    });

    testWidgets('failed purchase shows Play\'s message; cancelled shows nothing', (tester) async {
      final e = Entitlements.memory();
      final billing = FakeBillingService(
        buyResult: const PurchaseResult(PurchaseOutcome.failed, 'Your card was declined.'),
      );
      await pump(tester, e, billing);
      await tester.tap(find.byKey(const ValueKey('proPlan_monthly')));
      await tester.pumpAndSettle();
      expect(find.text('Your card was declined.'), findsOneWidget);
      billing.buyResult = const PurchaseResult(PurchaseOutcome.cancelled);
      await tester.tap(find.byKey(const ValueKey('proPlan_monthly')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('proStatus')), findsNothing);
      expect(e.isPro, isFalse);
    });

    testWidgets('no plans (Play missing or product not set up) explains why', (tester) async {
      await pump(
        tester,
        Entitlements.memory(),
        FakeBillingService(plansResult: const ProPlans([], problem: 'PoseCam Pro isn\'t on sale yet.')),
      );
      expect(find.text('PoseCam Pro isn\'t on sale yet.'), findsOneWidget);
      expect(find.byKey(const Key('proRestore')), findsOneWidget);
    });

    testWidgets('restore: found → Pro; none → message; offline → message', (tester) async {
      final e = Entitlements.memory();
      final billing = FakeBillingService(subscribed: false);
      await pump(tester, e, billing);
      await tester.tap(find.byKey(const Key('proRestore')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No PoseCam Pro subscription found'), findsOneWidget);
      billing.subscribed = null;
      await tester.tap(find.byKey(const Key('proRestore')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Couldn\'t reach Google Play'), findsOneWidget);
      billing.subscribed = true;
      await tester.tap(find.byKey(const Key('proRestore')));
      await tester.pumpAndSettle();
      expect(e.isPro, isTrue);
      expect(find.text('PoseCam Pro restored.'), findsOneWidget);
    });

    testWidgets('Pro users see "active" and a link to manage the subscription', (tester) async {
      final billing = FakeBillingService();
      await pump(tester, Entitlements.memory(pro: true), billing);
      expect(find.text('PoseCam Pro is active'), findsOneWidget);
      expect(find.byKey(const ValueKey('proPlan_yearly')), findsNothing);
      await tester.tap(find.byKey(const Key('proManage')));
      expect(billing.manageOpened, 1);
    });
  });

  group('subscription state at start', () {
    test('Play says expired → Pro off; Play unreachable → cached Pro kept', () async {
      final e = Entitlements.memory(pro: true);
      await FakeBillingService(subscribed: null).start(e);
      expect(e.isPro, isTrue);
      await FakeBillingService(subscribed: false).start(e);
      expect(e.isPro, isFalse);
      expect(e.showsAds, isTrue);
    });

    test('Simulate Pro (debug) is separate from the purchase and survives a Play check', () async {
      final e = Entitlements.memory()..simulatedPro = true;
      await FakeBillingService(subscribed: false).start(e);
      expect(e.isPro, isTrue);
      expect(e.purchasedPro, isFalse);
    });
  });

  testWidgets('Settings: Pro row opens the sheet with plans', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Monetization(
        entitlements: Entitlements.memory(),
        ads: FakeAdService(),
        billing: FakeBillingService(),
        child: MaterialApp(
          theme: PoseCamTheme.dark(),
          home: SettingsScreen(preferences: AppPreferences.memory(), referenceService: FakeReferenceService()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsPro')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('proPlan_monthly')), findsOneWidget);
  });
}
