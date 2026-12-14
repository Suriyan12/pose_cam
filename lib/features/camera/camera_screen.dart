import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/errors/camera_error.dart';
import '../../core/navigation.dart';
import '../../core/preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/camera_format.dart';
import '../gallery/gallery_screen.dart';
import '../gallery/gallery_service.dart';
import '../monetization/ad_service.dart';
import '../monetization/entitlements.dart';
import '../monetization/monetization.dart';
import '../pose/pose_controller.dart';
import '../pose/pose_service.dart';
import '../pose/pose_widgets.dart';
import '../reference/reference_service.dart';
import 'camera_controller.dart';
import 'camera_models.dart';
import 'camera_service.dart';
import 'camera_state.dart';
import 'overlay/overlay_controller.dart';
import 'overlay/overlay_controls.dart';
import 'overlay/reference_overlay.dart';
import 'widgets/camera_controls.dart';
import 'widgets/camera_preview.dart';
import 'widgets/capture_button.dart';
import 'widgets/preview_overlays.dart';

enum _Panel { none, pro, settings }

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, this.service, this.reference, this.preferences, this.gallery, this.poseService});

  /// Injected in tests; defaults to the real platform-channel service.
  final CameraService? service;

  /// Reference photo shown as a transparent overlay; null for a plain camera.
  final ReferenceImage? reference;

  /// Injected in tests; otherwise loaded from device storage.
  final AppPreferences? preferences;

  /// Injected in tests; opens saved photos in the system viewer.
  final GalleryService? gallery;

  /// Injected in tests; detects the pose in the reference image.
  final PoseService? poseService;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with RouteAware, WidgetsBindingObserver {
  late final CameraService _service = widget.service ?? CameraService();
  late final CameraController _controller = CameraController(
    _service,
    raw: _wantsRaw,
    poseAnalysis: _wantsPoseAnalysis,
  );

  /// Free/Pro state and ads (read without a dependency: usable from initState).
  late final (Entitlements, AdService) _monetization = Monetization.read(context);
  Entitlements get _entitlements => _monetization.$1;
  bool _tookPhoto = false;
  late final PoseController? _pose = widget.reference == null
      ? null
      : PoseController(
          camera: _service,
          overlay: _overlay,
          reference: widget.reference!,
          poseService: widget.poseService ?? const PoseService(),
          enabled: _prefs.poseMatch,
          showSkeleton: _prefs.poseSkeleton,
          startSession: _entitlements.tryStartPoseSession,
        );
  late final AppPreferences _prefs = widget.preferences ?? (AppPreferences()..init());
  late final OverlayController _overlay = OverlayController(opacity: _prefs.defaultOpacity);
  late final GalleryService _gallery = widget.gallery ?? GalleryService();
  StreamSubscription<String>? _notices;
  bool _shutterBlink = false;
  _Panel _panel = _Panel.none;

  // Pinch-to-zoom state (used when the overlay is not taking gestures).
  bool _overlayGesture = false;
  bool _zooming = false;
  double _zoomStart = 1;
  double _zoomScaleBase = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _notices = _controller.notices.listen(_showMessage);
    _prefs.addListener(_onPreferences);
    _entitlements.addListener(_onPreferences);
    _controller.addListener(_onCameraState);
    _controller.initialize();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _notices?.cancel();
    _prefs.removeListener(_onPreferences);
    _entitlements.removeListener(_onPreferences);
    _controller.removeListener(_onCameraState);
    // Full-screen ads only between visits, never while shooting.
    _monetization.$2.onLeftCamera(tookPhoto: _tookPhoto);
    _pose?.dispose();
    _controller.dispose();
    _overlay.dispose();
    super.dispose();
  }

  // Another page pushed on top of the camera: release the camera until we are visible again.
  // (Popups such as menus and dialogs are not reported; see routeObserver.)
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

  final _previewKey = GlobalKey();

  /// Messages float over the bottom of the preview, so they never cover the shutter, the overlay
  /// controls or an open panel.
  EdgeInsets _messageMargin() {
    final box = _previewKey.currentContext?.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context).height;
    if (box == null || !box.hasSize) return const EdgeInsets.fromLTRB(16, 0, 16, 140);
    final previewBottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    return EdgeInsets.fromLTRB(16, 0, 16, (screen - previewBottom + 12).clamp(16.0, screen * 0.8));
  }

  SnackBar _message(
    Widget content, {
    Key? key,
    Duration duration = const Duration(seconds: 3),
    SnackBarAction? action,
  }) => SnackBar(
    key: key,
    content: content,
    duration: duration,
    action: action,
    // A custom margin is only valid for floating snackbars; don't rely on the app theme for it.
    behavior: SnackBarBehavior.floating,
    margin: _messageMargin(),
  );

  /// Keeps the session in line with preferences (e.g. RAW turned on in Settings, or stored values
  /// arriving after startup).
  void _onPreferences() {
    if (_controller.state.raw != _wantsRaw) _controller.setRaw(_wantsRaw);
    if (_entitlements.poseUnlimited) _pose?.unlock();
    if (_controller.state.poseAnalysis != _wantsPoseAnalysis) _controller.setPoseAnalysis(_wantsPoseAnalysis);
    _pose?.enabled = _prefs.poseMatch;
    _pose?.showSkeleton = _prefs.poseSkeleton;
  }

  bool get _wantsPoseAnalysis => widget.reference != null && _prefs.poseMatch;

  /// RAW needs Pro; a stored "on" from before is ignored while on the free version.
  bool get _wantsRaw => _prefs.raw && _entitlements.raw;

  /// Today's free pose matches are used up: offer a rewarded ad or Pro.
  Future<void> _unlockPose() async {
    final ads = _monetization.$2;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: PoseCamColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          key: const Key('poseUnlockSheet'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pose match', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'You have used today\'s ${Entitlements.freePoseSessionsPerDay} free pose matches. Watch a short '
                'video to use pose match for the next hour, or get PoseCam Pro for unlimited pose match.',
                style: PoseCamText.caption,
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('poseWatchAd'),
                  icon: const Icon(Icons.play_circle_outline),
                  label: const Text('Watch a short video'),
                  onPressed: () => Navigator.pop(context, 'ad'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  key: const Key('poseSeePro'),
                  onPressed: () => Navigator.pop(context, 'pro'),
                  child: const Text('See PoseCam Pro'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'pro') {
      await showProSheet(context, reason: 'Unlimited pose match is part of PoseCam Pro.');
    } else if (choice == 'ad') {
      final earned = await ads.showRewarded();
      if (!mounted) return;
      if (earned) {
        _entitlements.grantPoseUnlock();
        _pose?.unlock();
        _showMessage('Pose match unlocked for 1 hour.');
      } else {
        _showMessage('No video is available right now. Check your connection and try again.');
      }
    }
  }

  /// Pose match follows the camera session (analysis stream present or not, preview aspect).
  void _onCameraState() {
    final pose = _pose;
    if (pose == null) return;
    final s = _controller.state;
    final info = s.openInfo;
    final live = info != null && (s.status == CameraStatus.ready || s.status == CameraStatus.capturing);
    if (info != null) pose.previewAspect = PreviewTransform.of(info).aspectRatio;
    pose.onCameraSession(live ? info : null);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(_message(Text(message)));
  }

  Future<void> _onShutter() async {
    final state = _controller.state;
    if (state.countdown != null) {
      _controller.cancelCountdown();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final timer = _prefs.timerSeconds;
      CaptureResult? r;
      if (timer > 0) {
        r = await _controller.captureWithTimer(timer);
        if (r == null) return; // cancelled
      } else {
        _blink();
        r = await _controller.capture();
      }
      if (timer > 0) _blink();
      _tookPhoto = true;
      final saved = r;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          _message(
            Text('Saved to Pictures/PoseCam · ${saved.width}×${saved.height}${saved.rawUri != null ? ' + DNG' : ''}'),
            key: const Key('savedSnackBar'),
            action: SnackBarAction(label: 'View', onPressed: () => _view(saved)),
          ),
        );
    } on CameraError catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(_message(Text(e.userMessage)));
    }
  }

  Future<void> _view(CaptureResult r) async {
    try {
      await _gallery.view(r.uri);
    } on GalleryException catch (e) {
      _showMessage(e.userMessage);
    }
  }

  void _blink() {
    HapticFeedback.mediumImpact();
    setState(() => _shutterBlink = true);
    Future<void>.delayed(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _shutterBlink = false);
    });
  }

  /// Panels change the layout under any floating message, so dismiss it when one opens/closes.
  void _togglePanel(_Panel p) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => _panel = _panel == p ? _Panel.none : p);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PoseCamColors.black,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_controller, _prefs]),
          builder: (context, _) {
            final s = _controller.state;
            return Column(
              children: [
                _TopBar(state: s, controller: _controller),
                Expanded(key: _previewKey, child: _buildPreviewArea(s)),
                if (widget.reference != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: OverlayControls(
                      controller: _overlay,
                      skeletonOn: _pose != null && _prefs.poseMatch ? _prefs.poseSkeleton : null,
                      onToggleSkeleton: () => _prefs.poseSkeleton = !_prefs.poseSkeleton,
                    ),
                  ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topCenter,
                  child: switch (_panel) {
                    _Panel.pro => ProControlsPanel(key: const Key('proPanel'), state: s, controller: _controller),
                    _Panel.settings => CameraSettingsPanel(
                      key: const Key('settingsPanel'),
                      state: s,
                      controller: _controller,
                      prefs: _prefs,
                    ),
                    _Panel.none => const SizedBox(width: double.infinity),
                  },
                ),
                ZoomBar(state: s, controller: _controller),
                _BottomBar(
                  state: s,
                  panel: _panel,
                  gallery: _gallery,
                  onShutter: _onShutter,
                  onSettings: () => _togglePanel(_Panel.settings),
                  onPro: () => _togglePanel(_Panel.pro),
                  onThumbnail: () {
                    final last = s.lastCapture;
                    if (last != null) _view(last);
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Preview rect = the capture frame. Camera texture, grid, reference overlay and the gesture
  /// layer all share it, so the overlay and focus taps line up with what will be captured.
  Widget _buildPreviewArea(CameraState s) {
    final reference = widget.reference;
    final aspect = s.openInfo != null ? PreviewTransform.of(s.openInfo!).aspectRatio : _portraitAspect(s.aspect);
    final previewing = s.openInfo != null && (s.status == CameraStatus.ready || s.status == CameraStatus.capturing);
    final settings = s.settings;
    return LayoutBuilder(
      builder: (context, constraints) {
        final rect = fitPreviewRect(constraints.biggest, aspect);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (previewing) CameraPreview(info: s.openInfo!),
                  CompositionGrid(type: _prefs.grid),
                  if (reference != null) ReferenceOverlay(reference: reference, controller: _overlay),
                  if (_pose != null) PoseSkeletonOverlay(controller: _pose),
                  if (previewing && settings.focusMode == FocusMode.point && settings.focusPoint != null)
                    FocusIndicator(point: settings.focusPoint!, exposure: s.exposure, locked: settings.aeAfLock),
                  IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _shutterBlink ? 0.85 : 0,
                      duration: Duration(milliseconds: _shutterBlink ? 30 : 160),
                      child: const ColoredBox(color: PoseCamColors.black),
                    ),
                  ),
                  _gestureLayer(s, rect.size),
                  if (previewing && (settings.focusMode == FocusMode.point || settings.aeAfLock))
                    Positioned(
                      top: 8,
                      left: 8,
                      child: _SmallPill(
                        key: const Key('resetFocus'),
                        label: 'Reset focus',
                        onTap: _controller.resetFocus,
                      ),
                    ),
                  if (previewing && (_panel == _Panel.pro || settings.manualExposure))
                    Positioned(left: 8, bottom: 8, child: _ExposureReadout(state: s)),
                  if (_pose != null && previewing)
                    Positioned(
                      top: 8,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: PoseMatchBadge(controller: _pose, onLockedTap: _unlockPose),
                      ),
                    ),
                  if (s.countdown != null) CountdownOverlay(seconds: s.countdown!),
                ],
              ),
            ),
            Positioned.fill(
              child: _StatusOverlay(state: s, controller: _controller),
            ),
            if (reference != null)
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: _overlay,
                  builder: (context, _) => _overlay.fullScreen
                      ? ReferenceFullScreenView(reference: reference, onClose: () => _overlay.fullScreen = false)
                      : const SizedBox.shrink(),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _gestureLayer(CameraState s, Size rectSize) {
    final cam = s.selectedCamera;
    final canTap = s.status == CameraStatus.ready && cam != null && (cam.supportsTapToFocus || cam.supportsTapToMeter);
    Offset norm(Offset p) => Offset((p.dx / rectSize.width).clamp(0.0, 1.0), (p.dy / rectSize.height).clamp(0.0, 1.0));
    return GestureDetector(
      key: const Key('previewGestureLayer'),
      behavior: HitTestBehavior.opaque,
      onTapUp: canTap ? (d) => _controller.focusAt(norm(d.localPosition)) : null,
      onLongPressStart: canTap ? (d) => _controller.focusAndLockAt(norm(d.localPosition)) : null,
      onScaleStart: (d) {
        _overlayGesture = widget.reference != null && _overlay.acceptsGestures;
        _zooming = false;
        if (_overlayGesture) _overlay.beginGesture(d.localFocalPoint);
      },
      onScaleUpdate: (d) {
        if (_overlayGesture) {
          _overlay.updateGesture(
            focalPoint: d.localFocalPoint,
            scale: d.scale,
            rotation: d.rotation,
            rectSize: rectSize,
          );
          return;
        }
        // Overlay locked or absent: two-finger pinch zooms the camera.
        final cam = _controller.state.selectedCamera;
        if (d.pointerCount < 2 || cam == null || !cam.supportsZoom) return;
        if (!_zooming) {
          _zooming = true;
          _zoomStart = _controller.state.settings.zoomRatio;
          _zoomScaleBase = d.scale;
        }
        final z = (_zoomStart * d.scale / _zoomScaleBase).clamp(cam.minZoom, cam.maxZoom);
        _controller.setZoom(z);
      },
      onScaleEnd: (_) {
        if (_overlayGesture) _overlay.endGesture();
        _overlayGesture = false;
        _zooming = false;
      },
    );
  }

  /// Expected portrait aspect before the camera reports its real preview size.
  double _portraitAspect(CaptureAspect a) => switch (a) {
    CaptureAspect.ratio16x9 => 9 / 16,
    CaptureAspect.ratio1x1 => 1,
    CaptureAspect.ratio4x3 || CaptureAspect.sensor => 3 / 4,
  };
}

class _SmallPill extends StatelessWidget {
  const _SmallPill({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: PoseCamColors.scrim,
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ),
    ),
  );
}

/// Live ISO / shutter / focus distance as reported by the camera for the current frames.
class _ExposureReadout extends StatelessWidget {
  const _ExposureReadout({required this.state});

  final CameraState state;

  @override
  Widget build(BuildContext context) {
    final e = state.exposure;
    final parts = [
      if (e?.iso != null) 'ISO ${e!.iso}',
      if (e?.exposureNs != null) CameraFormat.shutter(e!.exposureNs!),
      if (e?.focusDistance != null && (state.selectedCamera?.minFocusDistanceDiopters ?? 0) > 0)
        CameraFormat.focusDistance(e!.focusDistance!),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: PoseCamColors.scrim, borderRadius: BorderRadius.circular(6)),
      child: Text(parts.join('  ·  '), key: const Key('exposureReadout'), style: PoseCamText.readout),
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
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              lens,
              key: const Key('lensLabel'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: PoseCamColors.secondary, fontSize: 13, letterSpacing: 0.3),
            ),
          ),
          FlashButton(
            state: state,
            controller: controller,
            icon: (i) => _Upright(degrees: deg, child: i),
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
              child: Text(
                state.aspect == CaptureAspect.sensor ? 'FULL' : state.aspect.wire,
                style: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.5),
              ),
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
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.state,
    required this.panel,
    required this.gallery,
    required this.onShutter,
    required this.onSettings,
    required this.onPro,
    required this.onThumbnail,
  });

  final CameraState state;
  final _Panel panel;
  final GalleryService gallery;
  final VoidCallback onShutter;
  final VoidCallback onSettings;
  final VoidCallback onPro;
  final VoidCallback onThumbnail;

  @override
  Widget build(BuildContext context) {
    final info = state.openInfo;
    final output = info == null
        ? ' '
        : '${info.stillSize.width.toInt()} × ${info.stillSize.height.toInt()} · '
              '${CameraFormat.megapixels(info.stillSize.width, info.stillSize.height)}'
              '${info.rawSize != null ? ' · RAW' : ''}';
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Actual configured output, so the user always knows what will be saved.
          Text(
            output,
            key: const Key('outputSize'),
            style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SizedBox(
                width: 96,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _LastCaptureThumbnail(state: state, gallery: gallery, onTap: onThumbnail),
                    IconButton(
                      key: const Key('settingsToggle'),
                      tooltip: 'Timer, grid, resolution and RAW',
                      isSelected: panel == _Panel.settings,
                      icon: const Icon(Icons.tune),
                      selectedIcon: const Icon(Icons.tune, color: PoseCamColors.accent),
                      onPressed: onSettings,
                    ),
                  ],
                ),
              ),
              CaptureButton(
                key: const Key('captureButton'),
                enabled: state.canCapture || state.countdown != null,
                capturing: state.status == CameraStatus.capturing,
                saving: state.pendingSaves > 0,
                onPressed: onShutter,
              ),
              SizedBox(
                width: 96,
                child: TextButton(
                  key: const Key('proToggle'),
                  onPressed: onPro,
                  child: Text(
                    'PRO',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      color: panel == _Panel.pro ? PoseCamColors.accent : PoseCamColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Last photo taken in this session; tap opens it in the system viewer.
class _LastCaptureThumbnail extends StatelessWidget {
  const _LastCaptureThumbnail({required this.state, required this.gallery, required this.onTap});

  final CameraState state;
  final GalleryService gallery;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final last = state.lastCapture;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
      child: last == null ? const SizedBox(key: ValueKey('noThumb'), width: 44, height: 44) : _thumb(last),
    );
  }

  Widget _thumb(CaptureResult last) => Semantics(
    key: ValueKey(last.uri),
    button: true,
    label: 'View last photo',
    child: GestureDetector(
      key: const Key('lastCaptureThumbnail'),
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          border: Border.all(color: PoseCamColors.primary.withValues(alpha: 0.8), width: 1.5),
          borderRadius: BorderRadius.circular(7),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: MediaThumbnail(service: gallery, uri: last.uri, size: 132),
        ),
      ),
    ),
  );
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              key: const Key('statusMessage'),
              textAlign: TextAlign.center,
              style: const TextStyle(height: 1.4),
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              FilledButton(key: const Key('statusAction'), onPressed: onAction, child: Text(action!)),
            ],
          ],
        ),
      ),
    );
  }
}
