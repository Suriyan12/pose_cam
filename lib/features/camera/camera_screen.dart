import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/errors/camera_error.dart';
import '../../core/navigation.dart';
import '../../core/theme/app_theme.dart';
import 'camera_controller.dart';
import 'camera_models.dart';
import 'camera_service.dart';
import 'camera_state.dart';
import 'widgets/camera_preview.dart';
import 'widgets/capture_button.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.service});

  /// Injected in tests; defaults to the real platform-channel service.
  final CameraService? service;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with RouteAware, WidgetsBindingObserver {
  late final CameraController _controller = CameraController(widget.service ?? CameraService());
  bool _flash = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  // Another route pushed on top of the camera: release the camera until we are visible again.
  @override
  void didPushNext() => _controller.suspend();

  @override
  void didPopNext() => _controller.resume();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from system settings after granting the permission there.
    final s = _controller.state.status;
    if (state == AppLifecycleState.resumed &&
        (s == CameraStatus.permissionDenied || s == CameraStatus.permissionPermanentlyDenied)) {
      _controller.initialize();
    }
  }

  Future<void> _capture() async {
    HapticFeedback.mediumImpact();
    setState(() => _flash = true);
    Future<void>.delayed(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _flash = false);
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await _controller.capture();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          key: const Key('savedSnackBar'),
          content: Text('Saved to Pictures/PoseCam · ${r.width}×${r.height}'),
          duration: const Duration(seconds: 2),
        ));
    } on CameraError catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PoseCamColors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final s = _controller.state;
            return Column(children: [
              _TopBar(state: s, controller: _controller),
              Expanded(
                child: Stack(fit: StackFit.expand, children: [
                  if (s.openInfo != null && (s.status == CameraStatus.ready || s.status == CameraStatus.capturing))
                    CameraPreview(info: s.openInfo!),
                  IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _flash ? 0.85 : 0,
                      duration: Duration(milliseconds: _flash ? 30 : 160),
                      child: const ColoredBox(color: PoseCamColors.black),
                    ),
                  ),
                  _StatusOverlay(state: s, controller: _controller),
                ]),
              ),
              _BottomBar(
                state: s,
                onCapture: _capture,
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// Rotates control icons so they stay upright when the phone is turned (the UI itself is
/// portrait-locked so the preview never jumps).
class _Upright extends StatelessWidget {
  const _Upright({required this.degrees, required this.child});

  final int degrees;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final q = (degrees ~/ 90) % 4;
    final turns = q == 3 ? 0.25 : -q * 0.25;
    return AnimatedRotation(turns: turns, duration: const Duration(milliseconds: 250), child: child);
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state, required this.controller});

  final CameraState state;
  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final cam = state.selectedCamera;
    final lens = cam == null
        ? ''
        : '${cam.facing == CameraFacing.front ? 'Front' : 'Back'}'
            '${cam.equivalentFocalLengthMm == null ? '' : ' · ${cam.equivalentFocalLengthMm!.round()}mm'}';
    final deg = state.deviceOrientation;
    return SizedBox(
      height: 56,
      child: Row(children: [
        IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Text(lens,
              key: const Key('lensLabel'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PoseCamColors.secondary, fontSize: 13, letterSpacing: 0.3)),
        ),
        TextButton(
          key: const Key('aspectButton'),
          onPressed: state.canReconfigure && state.cameraId != null
              ? () {
                  const order = CaptureAspect.values;
                  controller.setAspect(order[(order.indexOf(state.aspect) + 1) % order.length]);
                }
              : null,
          child: _Upright(
            degrees: deg,
            child: Text(state.aspect == CaptureAspect.sensor ? 'FULL' : state.aspect.wire,
                style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5)),
          ),
        ),
        if (state.hasFrontAndBack)
          IconButton(
            key: const Key('switchCamera'),
            tooltip: 'Switch camera',
            onPressed: state.canReconfigure ? controller.switchFacing : null,
            icon: _Upright(degrees: deg, child: const Icon(Icons.cameraswitch_outlined)),
          ),
        const SizedBox(width: 4),
      ]),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.state, required this.onCapture});

  final CameraState state;
  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    final info = state.openInfo;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // Actual configured output, so the user always knows what will be saved.
        Text(
          info == null ? ' ' : '${info.stillSize.width.toInt()} × ${info.stillSize.height.toInt()}',
          key: const Key('outputSize'),
          style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12),
        ),
        const SizedBox(height: 12),
        CaptureButton(
          key: const Key('captureButton'),
          enabled: state.canCapture,
          capturing: state.status == CameraStatus.capturing,
          saving: state.pendingSaves > 0,
          onPressed: onCapture,
        ),
      ]),
    );
  }
}

class _StatusOverlay extends StatelessWidget {
  const _StatusOverlay({required this.state, required this.controller});

  final CameraState state;
  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    return switch (state.status) {
      CameraStatus.initializing || CameraStatus.opening => const Center(
          child: SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      CameraStatus.permissionDenied => _Message(
          text: const CameraError(CameraErrorCode.permissionDenied).userMessage,
          action: 'Grant access',
          onAction: controller.retry,
        ),
      CameraStatus.permissionPermanentlyDenied => _Message(
          text: 'Camera access is turned off for PoseCam. Enable it in system settings.',
          action: 'Open settings',
          onAction: controller.openAppSettings,
        ),
      CameraStatus.noCamera => _Message(text: const CameraError(CameraErrorCode.noCamera).userMessage),
      CameraStatus.error => _Message(
          text: state.error?.userMessage ?? const CameraError(CameraErrorCode.unknown).userMessage,
          action: 'Retry',
          onAction: controller.retry,
        ),
      CameraStatus.ready || CameraStatus.capturing || CameraStatus.closed => const SizedBox.shrink(),
    };
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(text, key: const Key('statusMessage'), textAlign: TextAlign.center, style: const TextStyle(height: 1.4)),
          if (action != null) ...[
            const SizedBox(height: 20),
            FilledButton(key: const Key('statusAction'), onPressed: onAction, child: Text(action!)),
          ],
        ]),
      ),
    );
  }
}
