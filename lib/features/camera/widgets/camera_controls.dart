import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/preferences.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/camera_format.dart';
import '../../../shared/widgets/pill.dart';
import '../../monetization/monetization.dart';
import '../camera_controller.dart';
import '../camera_models.dart';
import '../camera_state.dart';

const _chipText = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.2);

// ------------------------------------------------------------------ zoom

/// Continuous zoom across the camera's real zoom range: a slider on a logarithmic scale
/// (so 0.6×→1× gets as much room as 3×→5×), values in 0.1× steps (1.5×, 2.5×…), a light
/// snap and haptic tick at the lens marks, and tappable mark labels to jump straight to one.
class ZoomBar extends StatefulWidget {
  const ZoomBar({super.key, required this.state, required this.controller});

  final CameraState state;
  final CameraController controller;

  /// Marks shown under the slider: the widest zoom (if below 1×), 1×, then 2×, 3×, 5×, 10×
  /// where the camera reaches them.
  static List<double> marks(CameraInfo cam) => <double>{
    if (cam.minZoom < 0.95) cam.minZoom,
    1,
    for (final z in [2.0, 3.0, 5.0, 10.0])
      if (z <= cam.maxZoom + 1e-3) z,
  }.toList()..sort();

  /// Snap distance on the 0..1 slider scale.
  static const snapDistance = 0.025;

  /// Maps a slider position (0..1) to a zoom ratio: log scale, snapped to a nearby mark,
  /// otherwise rounded to 0.1× (the range ends are kept exactly).
  static double zoomFor(double t, double min, double max, List<double> marks) {
    double toT(double z) => (math.log(z) - math.log(min)) / (math.log(max) - math.log(min));
    final raw = math.exp(math.log(min) + t.clamp(0.0, 1.0) * (math.log(max) - math.log(min)));
    for (final m in marks) {
      if ((toT(m) - t).abs() <= snapDistance) return m;
    }
    if (t <= 0) return min;
    if (t >= 1) return max;
    return ((raw * 10).round() / 10).clamp(min, max);
  }

  static double positionFor(double zoom, double min, double max) =>
      ((math.log(zoom.clamp(min, max)) - math.log(min)) / (math.log(max) - math.log(min))).clamp(0.0, 1.0);

  @override
  State<ZoomBar> createState() => _ZoomBarState();
}

class _ZoomBarState extends State<ZoomBar> {
  /// Value shown while the finger is on the slider (the camera may lag a frame behind).
  double? _dragZoom;
  double? _lastSnap;

  static const _inset = 14.0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final cam = state.selectedCamera;
    if (cam == null || !cam.supportsZoom) return const SizedBox(height: 40);
    final min = cam.minZoom, max = cam.maxZoom;
    final marks = ZoomBar.marks(cam);
    final current = _dragZoom ?? state.settings.zoomRatio;
    final enabled = state.status == CameraStatus.ready;

    // Accessibility step: the next 0.1× value (or the range end) in each direction.
    double step(int dir) {
      final next = ((current * 10).round() + dir) / 10;
      return next.clamp(min, max).toDouble();
    }

    void apply(double z) {
      final snapped = marks.contains(z) ? z : null;
      if (snapped != null && snapped != _lastSnap) HapticFeedback.selectionClick();
      _lastSnap = snapped;
      setState(() => _dragZoom = z);
      widget.controller.setZoom(z);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(
              CameraFormat.zoom(current),
              key: const Key('zoomValue'),
              textAlign: TextAlign.center,
              style: _chipText.copyWith(fontSize: 14, color: PoseCamColors.accent),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final track = box.maxWidth - 2 * _inset;
                return SizedBox(
                  height: 52,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: 32,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            padding: const EdgeInsets.symmetric(horizontal: _inset),
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                          ),
                          // Material's Slider semantics trip a framework assertion when a route
                          // covers the camera, so the slider's own semantics are replaced by an
                          // equivalent adjustable node (TalkBack: "Zoom 2.5×", swipe to step).
                          child: Semantics(
                            slider: true,
                            label: 'Zoom',
                            value: CameraFormat.zoom(current),
                            increasedValue: CameraFormat.zoom(step(1)),
                            decreasedValue: CameraFormat.zoom(step(-1)),
                            onIncrease: enabled ? () => widget.controller.setZoom(step(1)) : null,
                            onDecrease: enabled ? () => widget.controller.setZoom(step(-1)) : null,
                            child: ExcludeSemantics(
                              child: Slider(
                                key: const Key('zoomSlider'),
                                value: ZoomBar.positionFor(current, min, max),
                                onChanged: enabled ? (t) => apply(ZoomBar.zoomFor(t, min, max, marks)) : null,
                                onChangeEnd: (_) => setState(() {
                                  _dragZoom = null;
                                  _lastSnap = null;
                                }),
                              ),
                            ),
                          ),
                        ),
                      ),
                      for (final m in marks)
                        Positioned(
                          // Centred under its mark, but kept inside the row (labels outside
                          // their parent break hit-testing and semantics geometry).
                          left: (_inset + track * ZoomBar.positionFor(m, min, max) - 22).clamp(0.0, box.maxWidth - 44),
                          top: 28,
                          width: 44,
                          height: 24,
                          child: InkWell(
                            key: ValueKey('zoom_$m'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: enabled ? () => widget.controller.setZoom(m) : null,
                            child: Center(
                              child: Text(
                                CameraFormat.zoom(m),
                                style: _chipText.copyWith(
                                  fontSize: 11,
                                  color: (m - current).abs() < 0.05 ? PoseCamColors.primary : PoseCamColors.secondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ flash

class FlashButton extends StatelessWidget {
  const FlashButton({super.key, required this.state, required this.controller, required this.icon});

  final CameraState state;
  final CameraController controller;

  /// Wraps the icon (for rotation with the device).
  final Widget Function(Widget) icon;

  /// Flash modes this camera can use right now (AE-driven flash needs auto exposure).
  static List<FlashSetting> available(CameraInfo cam, CameraSettings s) => [
    FlashSetting.off,
    if (!s.manualExposure && cam.aeModes.contains(2)) FlashSetting.auto,
    if (!s.manualExposure && cam.aeModes.contains(3)) FlashSetting.on,
    FlashSetting.torch,
  ];

  @override
  Widget build(BuildContext context) {
    final cam = state.selectedCamera;
    if (cam == null || !cam.hasFlash) return const SizedBox.shrink();
    final current = state.settings.flash;
    final modes = available(cam, state.settings);
    final iconData = switch (current) {
      FlashSetting.off => Icons.flash_off,
      FlashSetting.auto => Icons.flash_auto,
      FlashSetting.on => Icons.flash_on,
      FlashSetting.torch => Icons.flashlight_on_outlined,
    };
    return IconButton(
      key: const Key('flashButton'),
      tooltip: 'Flash: ${current.name}',
      onPressed: state.status == CameraStatus.ready
          ? () {
              final i = modes.indexOf(current);
              controller.setFlash(modes[(i + 1) % modes.length]);
            }
          : null,
      icon: icon(Icon(iconData, color: current == FlashSetting.off ? null : PoseCamColors.accent)),
    );
  }
}

// ------------------------------------------------------------------ pro panel

enum ProTab { ev, iso, shutter, focus, wb }

/// Manual controls. A tab is only shown when the open camera actually supports it.
class ProControlsPanel extends StatefulWidget {
  const ProControlsPanel({super.key, required this.state, required this.controller});

  final CameraState state;
  final CameraController controller;

  static List<ProTab> supportedTabs(CameraInfo cam) => [
    if (cam.supportsExposureCompensation) ProTab.ev,
    if (cam.supportsManualIso && cam.isoRange != null) ProTab.iso,
    if (cam.supportsManualShutter && cam.exposureTimeRangeNs != null) ProTab.shutter,
    if (cam.supportsManualFocus) ProTab.focus,
    if (cam.whiteBalancePresets.length > 1 || cam.colorTemperatureRange != null) ProTab.wb,
  ];

  @override
  State<ProControlsPanel> createState() => _ProControlsPanelState();
}

class _ProControlsPanelState extends State<ProControlsPanel> {
  ProTab? _tab;

  // Values shown while a slider is being dragged (the engine's applied value arrives after).
  double? _dragEv;
  double? _dragFocus;
  double? _dragKelvin;

  @override
  Widget build(BuildContext context) {
    final cam = widget.state.selectedCamera;
    if (cam == null) return const SizedBox.shrink();
    final tabs = ProControlsPanel.supportedTabs(cam);
    if (tabs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'This camera does not expose manual controls to apps.',
          key: Key('noManualControls'),
          style: TextStyle(color: PoseCamColors.secondary, fontSize: 12),
        ),
      );
    }
    final tab = tabs.contains(_tab) ? _tab! : tabs.first;
    final s = widget.state.settings;
    final enabled = widget.state.status == CameraStatus.ready;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 36,
          child: SingleChildScrollView(
            key: const Key('proTabs'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                for (final t in tabs)
                  Pill(
                    key: ValueKey('proTab_${t.name}'),
                    label: _tabLabel(t, s, cam),
                    selected: t == tab,
                    onTap: () => setState(() => _tab = t),
                  ),
                if (cam.supportsTapToFocus || cam.supportsTapToMeter)
                  Pill(
                    key: const Key('aeAfLock'),
                    label: s.aeAfLock ? 'AE/AF LOCKED' : 'AE/AF LOCK',
                    selected: s.aeAfLock,
                    onTap: enabled ? () => widget.controller.setAeAfLock(!s.aeAfLock) : null,
                  ),
              ],
            ),
          ),
        ),
        SizedBox(height: 52, child: _content(tab, cam, s, enabled)),
      ],
    );
  }

  String _tabLabel(ProTab t, CameraSettings s, CameraInfo cam) => switch (t) {
    ProTab.ev => 'EV ${CameraFormat.ev(s.evIndex, cam.exposureCompensationStep ?? 0)}',
    ProTab.iso => s.iso != null ? 'ISO ${s.iso}' : (s.derivedIso != null ? 'ISO ${s.derivedIso} fixed' : 'ISO Auto'),
    ProTab.shutter =>
      s.exposureNs != null
          ? CameraFormat.shutter(s.exposureNs!)
          : (s.derivedExposureNs != null ? '${CameraFormat.shutter(s.derivedExposureNs!)} fixed' : 'Shutter Auto'),
    ProTab.focus => s.focusMode == FocusMode.manual ? 'MF ${CameraFormat.focusDistance(s.focusDistance ?? 0)}' : 'AF',
    ProTab.wb => s.kelvin != null ? CameraFormat.kelvin(s.kelvin!) : 'WB ${AwbMode.label(s.awbMode)}',
  };

  Widget _content(ProTab tab, CameraInfo cam, CameraSettings s, bool enabled) {
    final c = widget.controller;
    final (entitlements, _) = Monetization.of(context);
    if (!entitlements.manualControls && (tab == ProTab.iso || tab == ProTab.shutter || tab == ProTab.focus)) {
      final what = switch (tab) {
        ProTab.iso => 'Manual ISO',
        ProTab.shutter => 'Manual shutter speed',
        _ => 'Manual focus',
      };
      return Row(
        key: const Key('manualLocked'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock_outline, size: 16, color: PoseCamColors.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$what is part of PoseCam Pro',
              style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12),
            ),
          ),
          TextButton(
            key: const Key('manualSeePro'),
            onPressed: () => showProSheet(context, reason: '$what is part of PoseCam Pro.'),
            child: const Text('See Pro'),
          ),
        ],
      );
    }
    switch (tab) {
      case ProTab.ev:
        final r = cam.exposureCompensationRange!;
        return Slider(
          key: const Key('evSlider'),
          min: r[0].toDouble(),
          max: r[1].toDouble(),
          divisions: r[1] - r[0],
          value: (_dragEv ?? s.evIndex.toDouble()).clamp(r[0].toDouble(), r[1].toDouble()),
          label: CameraFormat.ev((_dragEv ?? s.evIndex.toDouble()).round(), cam.exposureCompensationStep!),
          onChanged: enabled && !s.manualExposure ? (v) => setState(() => _dragEv = v) : null,
          onChangeEnd: (v) {
            setState(() => _dragEv = null);
            c.setEv(v.round());
          },
        );
      case ProTab.iso:
        final stops = CameraFormat.isoStops(cam.isoRange![0], cam.isoRange![1]);
        return _StopList(
          keyPrefix: 'iso',
          autoSelected: s.iso == null,
          autoLabel: widget.state.exposure?.iso != null && s.iso == null
              ? 'Auto (${widget.state.exposure!.iso})'
              : 'Auto',
          values: stops,
          selected: s.iso,
          live: widget.state.exposure?.iso,
          label: (v) => '$v',
          onAuto: enabled ? () => c.setIso(null) : null,
          onSelect: enabled ? (v) => c.setIso(v) : null,
        );
      case ProTab.shutter:
        final stops = CameraFormat.shutterStops(cam.exposureTimeRangeNs![0], cam.exposureTimeRangeNs![1]);
        final live = widget.state.exposure?.exposureNs;
        return _StopList(
          keyPrefix: 'shutter',
          autoSelected: s.exposureNs == null,
          autoLabel: live != null && s.exposureNs == null ? 'Auto (${CameraFormat.shutter(live)})' : 'Auto',
          values: stops,
          selected: s.exposureNs,
          live: live,
          label: CameraFormat.shutter,
          onAuto: enabled ? () => c.setShutter(null) : null,
          onSelect: enabled ? (v) => c.setShutter(v) : null,
        );
      case ProTab.focus:
        final maxD = cam.minFocusDistanceDiopters;
        // Slider runs near (left) → infinity (right).
        final current = _dragFocus ?? (s.focusMode == FocusMode.manual ? 1 - (s.focusDistance ?? 0) / maxD : 1.0);
        return Row(
          children: [
            Pill(
              key: const Key('autoFocus'),
              label: 'AF',
              selected: s.focusMode != FocusMode.manual,
              onTap: enabled ? c.resetFocus : null,
            ),
            Expanded(
              child: Slider(
                key: const Key('focusSlider'),
                value: current.clamp(0.0, 1.0),
                label: CameraFormat.focusDistance((1 - current) * maxD),
                onChanged: enabled ? (v) => setState(() => _dragFocus = v) : null,
                onChangeEnd: (v) {
                  setState(() => _dragFocus = null);
                  c.setManualFocus((1 - v) * maxD);
                },
              ),
            ),
            SizedBox(
              width: 52,
              child: Text(
                s.focusMode == FocusMode.manual || _dragFocus != null
                    ? CameraFormat.focusDistance((1 - current) * maxD)
                    : 'Auto',
                style: _chipText.copyWith(color: PoseCamColors.secondary),
              ),
            ),
          ],
        );
      case ProTab.wb:
        final kr = cam.colorTemperatureRange;
        return Row(
          children: [
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final m in cam.whiteBalancePresets)
                    Pill(
                      key: ValueKey('wb_$m'),
                      label: AwbMode.label(m),
                      selected: s.kelvin == null && s.awbMode == m,
                      onTap: enabled ? () => c.setWhiteBalance(m) : null,
                    ),
                  if (kr != null)
                    Pill(
                      key: const Key('wb_kelvin'),
                      label: s.kelvin != null ? CameraFormat.kelvin(s.kelvin!) : 'Kelvin',
                      selected: s.kelvin != null,
                      onTap: enabled ? () => c.setKelvin(s.kelvin ?? ((kr[0] + kr[1]) ~/ 2)) : null,
                    ),
                ],
              ),
            ),
            if (kr != null && s.kelvin != null)
              SizedBox(
                width: 150,
                child: Slider(
                  key: const Key('kelvinSlider'),
                  min: kr[0].toDouble(),
                  max: kr[1].toDouble(),
                  value: (_dragKelvin ?? s.kelvin!.toDouble()).clamp(kr[0].toDouble(), kr[1].toDouble()),
                  onChanged: enabled ? (v) => setState(() => _dragKelvin = v) : null,
                  onChangeEnd: (v) {
                    setState(() => _dragKelvin = null);
                    c.setKelvin((v / 50).round() * 50);
                  },
                ),
              ),
          ],
        );
    }
  }
}

/// Horizontal list of stops. Keeps the selected value (or, in auto, the camera's live value)
/// scrolled into view.
class _StopList extends StatefulWidget {
  const _StopList({
    required this.keyPrefix,
    required this.autoSelected,
    required this.autoLabel,
    required this.values,
    required this.selected,
    required this.label,
    required this.onAuto,
    required this.onSelect,
    this.live,
  });

  final String keyPrefix;
  final bool autoSelected;
  final String autoLabel;
  final List<int> values;
  final int? selected;
  final int? live;
  final String Function(int) label;
  final VoidCallback? onAuto;
  final void Function(int)? onSelect;

  @override
  State<_StopList> createState() => _StopListState();
}

class _StopListState extends State<_StopList> {
  final _focusKey = GlobalKey();
  int? _scrolledTo;

  int? get _target {
    final v = widget.selected ?? widget.live;
    return v == null ? null : CameraFormat.nearest(widget.values, v);
  }

  void _scrollToTarget() {
    final t = _target;
    if (t == null || t == _scrolledTo) return;
    _scrolledTo = t;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _focusKey.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(ctx, alignment: 0.5, duration: const Duration(milliseconds: 200));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final nearestSelected = widget.selected == null ? null : CameraFormat.nearest(widget.values, widget.selected!);
    final target = _target;
    _scrollToTarget();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          Pill(
            key: ValueKey('${widget.keyPrefix}_auto'),
            label: widget.autoLabel,
            selected: widget.autoSelected,
            onTap: widget.onAuto,
          ),
          for (final v in widget.values)
            KeyedSubtree(
              key: v == target ? _focusKey : null,
              child: Pill(
                key: ValueKey('${widget.keyPrefix}_$v'),
                label: widget.label(v),
                selected: !widget.autoSelected && v == nearestSelected,
                onTap: widget.onSelect == null ? null : () => widget.onSelect!(v),
              ),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ settings panel

/// Timer, composition grid and capture resolution.
class CameraSettingsPanel extends StatelessWidget {
  const CameraSettingsPanel({super.key, required this.state, required this.controller, required this.prefs});

  final CameraState state;
  final CameraController controller;
  final AppPreferences prefs;

  /// JPEG sizes offered for the current aspect: the largest standard sizes plus
  /// high-resolution sizes (marked HR), all straight from the camera's capability list.
  static List<(Size, bool)> resolutionChoices(CameraInfo cam, CaptureAspect aspect) {
    final ratio = switch (aspect) {
      CaptureAspect.ratio4x3 => 4 / 3,
      CaptureAspect.ratio16x9 => 16 / 9,
      CaptureAspect.ratio1x1 => 1.0,
      CaptureAspect.sensor => null,
    };
    bool matches(Size s) => ratio == null || ((s.width / s.height) - ratio).abs() < 0.02;
    final standard = cam.jpegSizes.where(matches).take(4).map((s) => (s, false));
    final hr = cam.jpegHighResolutionSizes.where(matches).map((s) => (s, true));
    return [...hr, ...standard];
  }

  /// The choices shown in the panel: [resolutionChoices], plus the configured size when it
  /// is a valid size that isn't among them, so the current selection is always visible.
  static List<(Size, bool)> visibleResolutions(CameraInfo cam, CaptureAspect aspect, Size? configured) {
    final choices = resolutionChoices(cam, aspect);
    if (configured == null || choices.any((c) => c.$1 == configured)) return choices;
    final hr = cam.jpegHighResolutionSizes.contains(configured);
    if (!hr && !cam.jpegSizes.contains(configured)) return choices;
    final all = [...choices, (configured, hr)];
    all.sort((a, b) => (b.$1.width * b.$1.height).compareTo(a.$1.width * a.$1.height));
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final cam = state.selectedCamera;
    final configured = state.openInfo?.stillSize;
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _row('Timer', selected: AppPreferences.timerChoices.indexOf(prefs.timerSeconds), [
              for (final t in AppPreferences.timerChoices)
                Pill(
                  key: ValueKey('timer_$t'),
                  label: t == 0 ? 'Off' : '${t}s',
                  selected: prefs.timerSeconds == t,
                  onTap: () => prefs.timerSeconds = t,
                ),
            ]),
            _row('Grid', selected: GridType.values.indexOf(prefs.grid), [
              for (final g in GridType.values)
                Pill(
                  key: ValueKey('gridType_${g.name}'),
                  label: g.label,
                  selected: prefs.grid == g,
                  onTap: () => prefs.grid = g,
                ),
            ]),
            if (cam != null && cam.supportsRaw)
              _row('RAW', selected: state.raw ? 1 : 0, [
                Pill(
                  key: const Key('rawOff'),
                  label: 'JPEG',
                  selected: !state.raw,
                  onTap: state.canReconfigure ? () => _setRaw(false) : null,
                ),
                Pill(
                  key: const Key('rawOn'),
                  label: Monetization.of(context).$1.raw ? 'JPEG + DNG' : 'JPEG + DNG · Pro',
                  selected: state.raw,
                  onTap: state.canReconfigure
                      ? () => Monetization.of(context).$1.raw
                            ? _setRaw(true)
                            : showProSheet(context, reason: 'RAW (DNG) photos are part of PoseCam Pro.')
                      : null,
                ),
              ]),
            if (cam != null)
              ...() {
                final sizes = visibleResolutions(cam, state.aspect, configured);
                return [
                  _row('Resolution', selected: sizes.indexWhere((c) => c.$1 == configured), [
                    for (final (i, (size, hr)) in sizes.indexed)
                      Pill(
                        key: ValueKey('res_${size.width.toInt()}x${size.height.toInt()}'),
                        label:
                            '${CameraFormat.megapixels(size.width, size.height)}${hr ? ' HR' : ''}'
                            '${i == 0 ? ' · Max' : ''}',
                        selected: configured == size,
                        onTap: state.canReconfigure ? () => controller.setStillSize(size) : null,
                      ),
                  ]),
                  const Padding(
                    key: Key('resolutionNote'),
                    padding: EdgeInsets.only(left: 78, bottom: 4),
                    child: Text(
                      'Max is the largest photo this camera offers to apps.',
                      style: TextStyle(color: PoseCamColors.secondary, fontSize: 11),
                    ),
                  ),
                ];
              }(),
          ],
        ),
      ),
    );
  }

  void _setRaw(bool on) {
    prefs.raw = on;
    controller.setRaw(on);
  }

  Widget _row(String title, List<Widget> children, {required int selected}) => SizedBox(
    height: 40,
    child: Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(title, style: const TextStyle(color: PoseCamColors.secondary, fontSize: 12)),
        ),
        Expanded(
          child: _ChoiceRow(key: ValueKey('row_$title'), selected: selected, children: children),
        ),
      ],
    ),
  );
}

/// A horizontally scrolling row of choices that keeps the selected one in view, so the
/// current value is never hidden off-screen.
class _ChoiceRow extends StatefulWidget {
  const _ChoiceRow({super.key, required this.selected, required this.children});

  final int selected;
  final List<Widget> children;

  @override
  State<_ChoiceRow> createState() => _ChoiceRowState();
}

class _ChoiceRowState extends State<_ChoiceRow> {
  final _selectedKey = GlobalKey();
  int? _scrolledTo;

  @override
  Widget build(BuildContext context) {
    final sel = widget.selected;
    if (sel >= 0 && sel != _scrolledTo) {
      final first = _scrolledTo == null;
      _scrolledTo = sel;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _selectedKey.currentContext;
        if (ctx != null && mounted) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: first ? Duration.zero : const Duration(milliseconds: 200),
          );
        }
      });
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, child) in widget.children.indexed)
            i == sel ? KeyedSubtree(key: _selectedKey, child: child) : child,
        ],
      ),
    );
  }
}
