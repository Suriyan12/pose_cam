import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/home/home_screen.dart';
import 'package:posecam/features/settings/app_info.dart';
import 'package:posecam/features/settings/settings_screen.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_reference_service.dart';

class _FakeAppInfo extends AppInfoService {
  const _FakeAppInfo(this.info);
  final AppInfo? info;
  @override
  Future<AppInfo?> load() async => info;
}

const _releaseInfo = AppInfo(
  versionName: '1.0.0',
  versionCode: 1,
  androidSdk: 37,
  permissions: ['android.permission.CAMERA'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() => tmp = Directory.systemTemp.createTempSync('posecam_settings_test'));
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<(AppPreferences, FakeReferenceService)> pumpSettings(
    WidgetTester tester, {
    AppInfo? info = _releaseInfo,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final prefs = AppPreferences.memory();
    final refs = FakeReferenceService(
      recentList: [
        testReference(tmp, name: 'r1.png'),
        testReference(tmp, name: 'r2.png'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        home: SettingsScreen(preferences: prefs, referenceService: refs, appInfo: _FakeAppInfo(info)),
      ),
    );
    await tester.pumpAndSettle();
    return (prefs, refs);
  }

  testWidgets('camera defaults change the shared preferences', (tester) async {
    final (prefs, _) = await pumpSettings(tester);
    await tester.tap(find.byKey(const ValueKey('settingsGrid_golden')));
    await tester.tap(find.byKey(const ValueKey('settingsTimer_10')));
    await tester.tap(find.byKey(const Key('settingsRaw')));
    await tester.pumpAndSettle();
    expect(prefs.grid, GridType.golden);
    expect(prefs.timerSeconds, 10);
    expect(prefs.raw, isTrue);
  });

  testWidgets('starting overlay opacity slider', (tester) async {
    final (prefs, _) = await pumpSettings(tester);
    expect(find.text('45%'), findsOneWidget);
    final slider = find.byKey(const Key('settingsOpacity'));
    await tester.tapAt(
      tester.getTopLeft(slider) + Offset(tester.getSize(slider).width * 0.15, tester.getSize(slider).height / 2),
    );
    await tester.pumpAndSettle();
    expect(prefs.defaultOpacity, lessThan(0.3));
    expect(find.text('${(prefs.defaultOpacity * 100).round()}%'), findsOneWidget);
  });

  testWidgets('clearing recent references asks first, then removes them', (tester) async {
    final (_, refs) = await pumpSettings(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('clearRecents')), 200);
    await tester.ensureVisible(find.byKey(const Key('clearRecents')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('clearRecents')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(refs.calls.where((c) => c.startsWith('delete')), isEmpty);
    await tester.tap(find.byKey(const Key('clearRecents')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirmClearRecents')));
    await tester.pumpAndSettle();
    expect(refs.calls.where((c) => c.startsWith('delete')), hasLength(2));
    expect(find.text('Removed 2 references'), findsOneWidget);
  });

  testWidgets('privacy, permissions and version come from the installed app', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('aboutVersion')), 200);
    expect(find.textContaining('never leave your phone'), findsOneWidget);
    expect(find.textContaining('shows ads from Google AdMob'), findsOneWidget);
    expect(find.text('Camera (to take photos)'), findsOneWidget);
    expect(find.text('Version 1.0.0 (1)'), findsOneWidget);
  });

  testWidgets('the INTERNET permission is explained as being for ads', (tester) async {
    await pumpSettings(
      tester,
      info: const AppInfo(
        versionName: '1.0.0',
        versionCode: 1,
        androidSdk: 37,
        permissions: ['android.permission.INTERNET', 'android.permission.CAMERA'],
      ),
    );
    await tester.scrollUntilVisible(find.byKey(const Key('permissionsInfo')), 200);
    expect(find.textContaining('Internet (ads in the free version)'), findsOneWidget);
  });

  testWidgets('licenses page opens', (tester) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('licenses')), 200);
    await tester.ensureVisible(find.byKey(const Key('licenses')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('licenses')));
    // The license list loads asynchronously (spinner), so don't wait for it to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('home opens settings; camera overlay starts at the chosen default opacity', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final prefs = AppPreferences.memory()..defaultOpacity = 0.7;
    final ref = testReference(tmp, name: 'ref.png');
    final refs = FakeReferenceService()..nextPick = ref;
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        navigatorObservers: [routeObserver],
        home: HomeScreen(preferences: prefs, referenceService: refs, cameraService: FakeCameraService()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('openSettings')));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('selectReference')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('useReference')));
    await tester.pumpAndSettle();
    expect(find.byType(CameraScreen), findsOneWidget);
    expect(find.text('70%'), findsOneWidget);
  });

  testWidgets('home fits a small phone with recents (scrolls instead of overflowing)', (tester) async {
    tester.view.physicalSize = const Size(720, 1280); // 360x640 dp
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final refs = FakeReferenceService(
      recentList: [
        testReference(tmp, name: 'a.png'),
        testReference(tmp, name: 'b.png'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        home: HomeScreen(
          preferences: AppPreferences.memory(),
          referenceService: refs,
          cameraService: FakeCameraService(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final page = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('selectReference')), 200, scrollable: page);
    expect(find.byKey(const Key('selectReference')), findsOneWidget);
  });

  test('app info parses the native map', () {
    final i = AppInfo.fromMap({
      'versionName': '1.2.3',
      'versionCode': 7,
      'androidSdk': 34,
      'permissions': ['a'],
    });
    expect(i.versionName, '1.2.3');
    expect(i.permissions, ['a']);
  });

  test('app info service tolerates a missing channel', () async {
    expect(await const AppInfoService(MethodChannel('nope')).load(), isNull);
  });

  testWidgets('privacy policy opens the hosted page', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        home: SettingsScreen(
          preferences: AppPreferences.memory(),
          referenceService: FakeReferenceService(),
          openUrl: (u) async => opened.add(u),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('privacyPolicy')), 200);
    await tester.ensureVisible(find.byKey(const Key('privacyPolicy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('privacyPolicy')));
    expect(opened, [AppLinks.privacyPolicy]);
  });
}
