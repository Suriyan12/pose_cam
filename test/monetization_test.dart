import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/gallery/gallery_screen.dart';
import 'package:posecam/features/home/home_screen.dart';
import 'package:posecam/features/monetization/ad_service.dart';
import 'package:posecam/features/monetization/entitlements.dart';
import 'package:posecam/features/monetization/monetization.dart';
import 'package:posecam/features/pose/pose_controller.dart';
import 'package:posecam/features/reference/reference_service.dart';
import 'package:posecam/features/settings/settings_screen.dart';

import 'fakes/fake_ad_service.dart';
import 'fakes/fake_camera_service.dart';
import 'fakes/fake_gallery_service.dart';
import 'fakes/fake_pose_service.dart';
import 'fakes/fake_reference_service.dart';

void main() {
  group('Entitlements', () {
    test('free: 3 pose sessions a day, reset the next day', () {
      var now = DateTime(2026, 12, 14, 10);
      final e = Entitlements.memory(clock: () => now);
      expect(e.showsAds, isTrue);
      expect([for (var i = 0; i < 4; i++) e.tryStartPoseSession()], [true, true, true, false]);
      expect(e.poseSessionsLeft, 0);
      now = DateTime(2026, 12, 15, 0, 1);
      expect(e.poseSessionsLeft, 3);
      expect(e.tryStartPoseSession(), isTrue);
    });

    test('a rewarded ad unlocks pose match for one hour', () {
      var now = DateTime(2026, 12, 14, 10);
      final e = Entitlements.memory(clock: () => now);
      for (var i = 0; i < 3; i++) {
        e.tryStartPoseSession();
      }
      e.grantPoseUnlock();
      expect(e.poseUnlimited, isTrue);
      expect(e.tryStartPoseSession(), isTrue);
      expect(e.poseUnlockedUntil, DateTime(2026, 12, 14, 11));
      now = DateTime(2026, 12, 14, 11, 0, 1);
      expect(e.poseUnlimited, isFalse);
      expect(e.tryStartPoseSession(), isFalse);
    });

    test('Pro: no ads and no limits', () {
      final e = Entitlements.memory(pro: true);
      expect(e.showsAds, isFalse);
      expect(e.manualControls && e.raw && e.poseUnlimited, isTrue);
      expect([for (var i = 0; i < 10; i++) e.tryStartPoseSession()], everyElement(isTrue));
    });
  });

  group('InterstitialPacer', () {
    test('only after a photo was taken, at most once every 3 minutes', () {
      var now = DateTime(2026, 12, 14, 10);
      final p = InterstitialPacer(clock: () => now);
      expect(p.shouldShow(tookPhoto: false), isFalse);
      expect(p.shouldShow(tookPhoto: true), isTrue);
      p.shown();
      now = now.add(const Duration(minutes: 2, seconds: 59));
      expect(p.shouldShow(tookPhoto: true), isFalse);
      now = now.add(const Duration(seconds: 1));
      expect(p.shouldShow(tookPhoto: true), isTrue);
    });
  });

  group('screens on the free version', () {
    late Directory tmp;
    late ReferenceImage reference;
    late List<ReferenceImage> sevenRefs;

    setUpAll(() {
      tmp = Directory.systemTemp.createTempSync('posecam_money_test');
      reference = testReference(tmp);
      sevenRefs = [for (var i = 0; i < 7; i++) testReference(tmp, name: 'r$i.png')];
    });
    tearDownAll(() => tmp.deleteSync(recursive: true));
    setUp(PoseController.cache.clear);

    Widget app(Widget home, {required Entitlements e, required AdService ads}) => Monetization(
      entitlements: e,
      ads: ads,
      child: MaterialApp(theme: PoseCamTheme.dark(), navigatorObservers: [routeObserver], home: home),
    );

    Future<void> setView(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
    }

    Future<(FakeCameraService, FakeAdService, Entitlements)> pumpCamera(
      WidgetTester tester, {
      ReferenceImage? ref,
      Entitlements? entitlements,
      FakeAdService? ads,
    }) async {
      await setView(tester);
      final camera = FakeCameraService();
      final e = entitlements ?? Entitlements.memory();
      final a = ads ?? FakeAdService();
      await tester.pumpWidget(
        app(
          CameraScreen(
            service: camera,
            reference: ref,
            preferences: AppPreferences.memory(),
            poseService: FakePoseService(pose: poseFrom(standingJoints)),
          ),
          e: e,
          ads: a,
        ),
      );
      await tester.pumpAndSettle();
      return (camera, a, e);
    }

    testWidgets('each camera visit with a reference uses one free pose match', (tester) async {
      final (camera, _, e) = await pumpCamera(tester, ref: reference);
      expect(e.poseSessionsLeft, 2);
      expect(find.text('No person in view'), findsOneWidget);
      expect(camera.poseDetection, isTrue);
    });

    testWidgets('after 3 a day pose match is locked; a watched ad unlocks it for an hour', (tester) async {
      final e = Entitlements.memory();
      for (var i = 0; i < 3; i++) {
        e.tryStartPoseSession();
      }
      final (camera, ads, _) = await pumpCamera(tester, ref: reference, entitlements: e);
      expect(find.text('Unlock pose match'), findsOneWidget);
      expect(camera.poseDetection, isFalse);

      await tester.tap(find.byKey(const Key('poseUnlock')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('poseUnlockSheet')), findsOneWidget);
      await tester.tap(find.byKey(const Key('poseWatchAd')));
      await tester.pumpAndSettle();
      expect(ads.rewardedShown, 1);
      expect(e.poseUnlimited, isTrue);
      expect(find.text('No person in view'), findsOneWidget);
      expect(camera.poseDetection, isTrue);
      expect(find.text('Pose match unlocked for 1 hour.'), findsOneWidget);
    });

    testWidgets('no ad available: stays locked and says why', (tester) async {
      final e = Entitlements.memory();
      for (var i = 0; i < 3; i++) {
        e.tryStartPoseSession();
      }
      final (_, _, _) = await pumpCamera(
        tester,
        ref: reference,
        entitlements: e,
        ads: FakeAdService(rewardResult: false),
      );
      await tester.tap(find.byKey(const Key('poseUnlock')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('poseWatchAd')));
      await tester.pumpAndSettle();
      expect(find.textContaining('No video is available'), findsOneWidget);
      expect(find.text('Unlock pose match'), findsOneWidget);
    });

    testWidgets('manual ISO is locked on free and opens the Pro sheet; Pro unlocks it', (tester) async {
      await pumpCamera(tester);
      await tester.tap(find.byKey(const Key('proToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('proTab_iso')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualLocked')), findsOneWidget);
      await tester.tap(find.byKey(const Key('manualSeePro')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('proSheet')), findsOneWidget);
    });

    testWidgets('Pro users get manual controls and no lock', (tester) async {
      await pumpCamera(tester, entitlements: Entitlements.memory(pro: true));
      await tester.tap(find.byKey(const Key('proToggle')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('proTab_iso')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manualLocked')), findsNothing);
    });

    testWidgets('leaving the camera reports whether a photo was taken (for the between-visits ad)', (tester) async {
      final (_, ads, _) = await pumpCamera(tester);
      await tester.tap(find.byKey(const Key('captureButton')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      expect(ads.leftCamera, [true]);
    });

    testWidgets('Pro users never trigger ads on leaving the camera', (tester) async {
      final (_, ads, _) = await pumpCamera(tester, entitlements: Entitlements.memory(pro: true));
      await tester.tap(find.byKey(const Key('captureButton')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      expect(ads.leftCamera, isEmpty);
    });

    testWidgets('home and gallery show a banner on free, none on Pro; camera never', (tester) async {
      await setView(tester);
      final ads = FakeAdService();
      final e = Entitlements.memory();
      await tester.pumpWidget(
        app(
          HomeScreen(preferences: AppPreferences.memory(), referenceService: FakeReferenceService()),
          e: e,
          ads: ads,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fakeBanner_home')), findsOneWidget);
      // The banner is only as tall as the ad; the home content stays on screen.
      expect(tester.getSize(find.byType(AdBanner)).height, 50);
      expect(find.byKey(const Key('selectReference')), findsOneWidget);
      e.purchasedPro = true;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fakeBanner_home')), findsNothing);

      await tester.pumpWidget(
        app(
          GalleryScreen(service: FakeGalleryService()),
          e: Entitlements.memory(),
          ads: ads,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fakeBanner_gallery')), findsOneWidget);

      await pumpCamera(tester, ads: ads);
      expect(find.byKey(const ValueKey('fakeBanner_home')), findsNothing);
      expect(find.byKey(const ValueKey('fakeBanner_gallery')), findsNothing);
    });

    testWidgets('free shows the 5 most recent references and a Pro tile for the rest', (tester) async {
      await setView(tester);
      final refs = sevenRefs;
      await tester.pumpWidget(
        app(
          HomeScreen(
            preferences: AppPreferences.memory(),
            referenceService: FakeReferenceService(recentList: refs),
          ),
          e: Entitlements.memory(),
          ads: FakeAdService(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('recent_${refs[0].path}')), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('moreRecentsPro')),
        find.byKey(const Key('recentReferences')),
        const Offset(-200, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('+2\nPro'), findsOneWidget);
      expect(find.byKey(ValueKey('recent_${refs[4].path}')), findsOneWidget);
      expect(find.byKey(ValueKey('recent_${refs[5].path}')), findsNothing);
      expect(find.byKey(ValueKey('recent_${refs[6].path}')), findsNothing);
    });

    testWidgets('settings: RAW asks for Pro on free; privacy choices when required', (tester) async {
      await setView(tester);
      final ads = FakeAdService()..privacyOptionsRequired = true;
      final prefs = AppPreferences.memory();
      await tester.pumpWidget(
        app(
          SettingsScreen(preferences: prefs, referenceService: FakeReferenceService()),
          e: Entitlements.memory(),
          ads: ads,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Get PoseCam Pro'), findsOneWidget);
      await tester.tap(find.byKey(const Key('privacyChoices')));
      await tester.pumpAndSettle();
      expect(ads.privacyOptionsShown, 1);

      await tester.scrollUntilVisible(find.byKey(const Key('settingsRaw')), 200);
      await tester.tap(find.byKey(const Key('settingsRaw')));
      await tester.pumpAndSettle();
      expect(prefs.raw, isFalse);
      expect(find.byKey(const Key('proSheet')), findsOneWidget);
    });
  });
}
