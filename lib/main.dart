import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/navigation.dart';
import 'core/preferences.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';
import 'features/monetization/ad_service.dart';
import 'features/monetization/entitlements.dart';
import 'features/monetization/monetization.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The UI is portrait-locked; photo orientation comes from the device's physical rotation
  // (native OrientationTracker), not from UI rotation. See docs/ARCHITECTURE.md §4.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: PoseCamColors.black,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: PoseCamColors.black,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  // Draw the first frame immediately; stored preferences arrive moments later and update the UI.
  final preferences = AppPreferences();
  final entitlements = Entitlements();
  final ads = GoogleAdService();
  runApp(PoseCamApp(preferences: preferences, entitlements: entitlements, ads: ads));
  preferences.init();
  // Ads (and Google's consent form, where required) only for the free version.
  entitlements.init().then((_) {
    if (entitlements.showsAds) ads.initialize();
  });
}

class PoseCamApp extends StatelessWidget {
  const PoseCamApp({super.key, this.preferences, this.entitlements, this.ads});

  /// Loaded once at startup and shared by every screen (in-memory defaults when absent, e.g. tests).
  final AppPreferences? preferences;

  /// Free/Pro state and ads; when absent (tests) everything is unlocked and there are no ads.
  final Entitlements? entitlements;
  final AdService? ads;

  @override
  Widget build(BuildContext context) {
    final app = MaterialApp(
      title: 'PoseCam',
      debugShowCheckedModeBanner: false,
      theme: PoseCamTheme.dark(),
      themeMode: ThemeMode.dark,
      navigatorObservers: [routeObserver],
      home: HomeScreen(preferences: preferences ?? AppPreferences.memory()),
    );
    final e = entitlements;
    if (e == null) return app;
    return Monetization(entitlements: e, ads: ads ?? const NoAdService(), child: app);
  }
}
