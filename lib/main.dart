import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/navigation.dart';
import 'core/preferences.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';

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
  runApp(PoseCamApp(preferences: preferences));
  preferences.init();
}

class PoseCamApp extends StatelessWidget {
  const PoseCamApp({super.key, this.preferences});

  /// Loaded once at startup and shared by every screen (in-memory defaults when absent, e.g. tests).
  final AppPreferences? preferences;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PoseCam',
      debugShowCheckedModeBanner: false,
      theme: PoseCamTheme.dark(),
      themeMode: ThemeMode.dark,
      navigatorObservers: [routeObserver],
      home: HomeScreen(preferences: preferences ?? AppPreferences.memory()),
    );
  }
}
