import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/navigation.dart';
import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The UI is portrait-locked; photo orientation comes from the device's physical rotation
  // (native OrientationTracker), not from UI rotation. See docs/ARCHITECTURE.md §4.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const PoseCamApp());
}

class PoseCamApp extends StatelessWidget {
  const PoseCamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PoseCam',
      debugShowCheckedModeBanner: false,
      theme: PoseCamTheme.dark(),
      navigatorObservers: [routeObserver],
      home: const HomeScreen(),
    );
  }
}
