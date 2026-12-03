import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'reference_service.dart';

/// Shows the chosen reference photo before entering the camera. Pops with `true` when the user
/// confirms.
class ReferencePreviewScreen extends StatelessWidget {
  const ReferencePreviewScreen({super.key, required this.reference});

  final ReferenceImage reference;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reference photo')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Center(
                  child: Image.file(
                    File(reference.path),
                    key: const Key('referencePreviewImage'),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, _, _) => const Text('This reference could not be displayed.'),
                  ),
                ),
              ),
            ),
            Text(
              '${reference.width} × ${reference.height}',
              style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  key: const Key('useReference'),
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('Use as reference'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
