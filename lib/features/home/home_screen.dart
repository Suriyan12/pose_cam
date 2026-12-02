import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../camera/camera_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.camera_outlined, size: 40, color: PoseCamColors.primary),
              const SizedBox(height: 20),
              Text(
                'PoseCam',
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Recreate any photo. Overlay a reference image on the live camera, '
                'match the pose and framing, and capture at full sensor quality.',
                style: text.bodyLarge?.copyWith(color: PoseCamColors.secondary, height: 1.4),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  key: const Key('openCamera'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CameraScreen()),
                  ),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Open camera'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
