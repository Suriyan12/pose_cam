import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/errors/camera_error.dart';
import '../../core/theme/app_theme.dart';
import 'camera_models.dart';
import 'camera_service.dart';
import 'widgets/camera_preview.dart';

/// Phase 2 verification screen for the native Camera2 engine: enumerate cameras, open/switch,
/// change capture aspect, capture a real still and show what was saved. Superseded by the full
/// camera screen in Phase 3/4.
class EngineTestScreen extends StatefulWidget {
  const EngineTestScreen({super.key, this.service});

  final CameraService? service;

  @override
  State<EngineTestScreen> createState() => _EngineTestScreenState();
}

class _EngineTestScreenState extends State<EngineTestScreen> {
  late final CameraService _service = widget.service ?? CameraService();
  StreamSubscription<CameraEvent>? _sub;

  PermissionStatus? _permission;
  List<CameraInfo> _cameras = const [];
  CameraInfo? _selected;
  CaptureAspect _aspect = CaptureAspect.ratio4x3;
  CameraOpenInfo? _openInfo;
  String _state = 'closed';
  bool _busy = false;
  CaptureResult? _lastCapture;
  String? _error;

  @override
  void initState() {
    super.initState();
    _sub = _service.events.listen(_onEvent);
    _start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    // Release the camera as soon as the screen goes away.
    _service.close().catchError((Object e) => debugPrint('close failed: $e'));
    super.dispose();
  }

  void _onEvent(CameraEvent e) {
    if (!mounted) return;
    setState(() {
      switch (e) {
        case CameraStateEvent(:final state, :final info):
          _state = state;
          if (info != null) _openInfo = info;
        case CameraErrorEvent(:final code, :final message):
          _error = CameraError(CameraErrorCode.fromWire(code), message).userMessage;
          debugPrint('camera error event: $code $message');
        default:
          break;
      }
    });
  }

  Future<void> _start() async {
    var status = await _service.checkPermission();
    if (status != PermissionStatus.granted) status = await _service.requestPermission();
    if (!mounted) return;
    setState(() => _permission = status);
    if (status != PermissionStatus.granted) return;
    await _guard(() async {
      final cameras = await _service.getCameras();
      if (cameras.isEmpty) throw const CameraError(CameraErrorCode.noCamera);
      _cameras = cameras;
      _selected = cameras.firstWhere((c) => c.facing == CameraFacing.back, orElse: () => cameras.first);
      await _open();
    });
  }

  Future<void> _open() async {
    final cam = _selected;
    if (cam == null) return;
    final info = await _service.open(cam.id, aspect: _aspect);
    if (mounted) setState(() => _openInfo = info);
  }

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on CameraError catch (e) {
      debugPrint('$e');
      if (mounted) setState(() => _error = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _capture() => _guard(() async {
        final result = await _service.capture();
        if (mounted) setState(() => _lastCapture = result);
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Camera engine test')),
      body: switch (_permission) {
        null => const Center(child: CircularProgressIndicator()),
        PermissionStatus.granted => _buildCamera(),
        final status => _buildPermissionDenied(status),
      },
    );
  }

  Widget _buildPermissionDenied(PermissionStatus status) {
    final permanent = status == PermissionStatus.permanentlyDenied;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('PoseCam needs camera access to take photos.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: permanent ? _service.openAppSettings : _start,
            child: Text(permanent ? 'Open settings' : 'Grant access'),
          ),
        ]),
      ),
    );
  }

  Widget _buildCamera() {
    final info = _openInfo;
    final text = Theme.of(context).textTheme;
    return Column(children: [
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final c in _cameras)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text('${c.id} · ${c.facing.name}'
                    '${c.equivalentFocalLengthMm == null ? '' : ' · ${c.equivalentFocalLengthMm!.round()}mm'}'),
                selected: c.id == _selected?.id,
                onSelected: _busy
                    ? null
                    : (_) => _guard(() async {
                          _selected = c;
                          await _open();
                        }),
              ),
            ),
        ]),
      ),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          for (final a in CaptureAspect.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(a.wire),
                selected: a == _aspect,
                onSelected: _busy
                    ? null
                    : (_) => _guard(() async {
                          _aspect = a;
                          await _open();
                        }),
              ),
            ),
        ]),
      ),
      Expanded(
        child: ColoredBox(
          color: PoseCamColors.black,
          child: info == null ? const Center(child: CircularProgressIndicator()) : CameraPreview(info: info),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: DefaultTextStyle(
          style: text.bodySmall!.copyWith(color: PoseCamColors.secondary, fontFeatures: const []),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('state: $_state'),
            if (info != null)
              Text('preview ${_fmt(info.previewSize)} · still ${_fmt(info.stillSize)} · '
                  'sensor ${info.sensorOrientation}° · ${info.handlesCropAndRotation ? 'SurfaceTexture' : 'ImageReader'}'),
            if (_selected != null)
              Text('hw ${_selected!.hardwareLevel} · max JPEG ${_selected!.maxJpegMegapixels.toStringAsFixed(1)} MP · '
                  'manual ${_selected!.supportsManualSensor} · raw ${_selected!.supportsRaw}'),
            if (_lastCapture != null)
              Text('saved ${_lastCapture!.displayName}: ${_lastCapture!.width}x${_lastCapture!.height}, '
                  '${(_lastCapture!.sizeBytes / 1e6).toStringAsFixed(2)} MB, '
                  'jpegOrientation ${_lastCapture!.jpegOrientation}, exif ${_lastCapture!.exifOrientation}'),
            if (_error != null) Text(_error!, style: const TextStyle(color: PoseCamColors.error)),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: SizedBox(
          width: 72,
          height: 72,
          child: FilledButton(
            key: const Key('capture'),
            style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
            onPressed: _busy || _state != 'previewing' ? null : _capture,
            child: _busy ? const CircularProgressIndicator(strokeWidth: 2) : const Icon(Icons.camera, size: 32),
          ),
        ),
      ),
    ]);
  }

  String _fmt(Size s) => '${s.width.toInt()}x${s.height.toInt()}';
}
