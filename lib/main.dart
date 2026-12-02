import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/home/home_screen.dart';

void main() {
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
      home: const HomeScreen(),
    );
  }
}
