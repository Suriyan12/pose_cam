import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/preferences.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/core/utils/camera_format.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/camera/widgets/camera_controls.dart';
import 'package:posecam/features/reference/reference_service.dart';

import 'fakes/fake_camera_service.dart';
import 'fakes/fake_reference_service.dart';

void main() {
  late Directory tmp;
  late ReferenceImage reference;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('posecam_pro_test');
    reference = testReference(tmp);
  });
  tearDownAll(() => tmp.deleteSync(recursive: true));

  Future<(FakeCameraService, AppPreferences)> pump(
    WidgetTester tester, {
    ReferenceImage? ref,
    FakeCameraService? svc,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final service = svc ?? FakeCameraService();
    final prefs = AppPreferences.memory();
    await tester.pumpWidget(
      MaterialApp(
        theme: PoseCamTheme.dark(),
        navigatorObservers: [routeObserver],
        home: CameraScreen(service: service, reference: ref, preferences: prefs),
      ),
    );
    await tester.pumpAndSettle();
    return (service, prefs);
  }

  Rect previewRect(WidgetTester tester) => tester.getRect(find.byType(Texture));

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> openPro(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('proToggle')));
    await tester.pumpAndSettle();
  }

  testWidgets('pro panel shows only tabs the camera supports', (tester) async {
    await pump(tester);
    await openPro(tester);
    for (final t in ['ev', 'iso', 'shutter', 'focus', 'wb']) {
      expect(find.byKey(ValueKey('proTab_$t')), findsOneWidget, reason: t);
    }
    // Switch to the front camera, which reports no manual controls.
    await tester.tap(find.byKey(const Key('switchCamera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('proTab_iso')), findsNothing);
    expect(find.byKey(const Key('noManualControls')), findsOneWidget);
  });

  testWidgets('ISO stop sends manual ISO; tab shows applied value and fixed shutter', (tester) async {
    final (service, _) = await pump(tester);
    await openPro(tester);
    await tapVisible(tester, find.byKey(const ValueKey('proTab_iso')));
    await tapVisible(tester, find.byKey(const ValueKey('iso_400')));
    expect(service.settingsUpdates.last, {'iso': 400});
    expect(find.text('ISO 400'), findsOneWidget);
    expect(find.text('1/100 fixed'), findsOneWidget, reason: 'engine froze the shutter at the auto value');

    await tapVisible(tester, find.byKey(const ValueKey('iso_auto')));
    expect(service.settingsUpdates.last, {'iso': null});
    expect(find.text('ISO Auto'), findsOneWidget);
  });

  testWidgets('shutter stop sends exposure time', (tester) async {
    final (service, _) = await pump(tester);
    await openPro(tester);
    await tapVisible(tester, find.byKey(const ValueKey('proTab_shutter')));
    await tapVisible(tester, find.byKey(const ValueKey('shutter_4000000')));
    expect(service.settingsUpdates.last, {'exposureNs': 4000000});
    expect(find.text('1/250'), findsWidgets);
  });

  testWidgets('unsupported setting shows the engine\'s message', (tester) async {
    final (service, _) = await pump(tester);
    service.unsupportedKeys = {'iso'};
    await openPro(tester);
    await tapVisible(tester, find.byKey(const ValueKey('proTab_iso')));
    await tapVisible(tester, find.byKey(const ValueKey('iso_400')));
    expect(find.text('Manual iso is not supported by this camera'), findsOneWidget);
    expect(find.text('ISO Auto'), findsOneWidget);
  });

  testWidgets('white balance presets offered are the supported ones', (tester) async {
    final (service, _) = await pump(tester);
    await openPro(tester);
    await tapVisible(tester, find.byKey(const ValueKey('proTab_wb')));
    expect(find.byKey(const ValueKey('wb_${AwbMode.daylight}')), findsOneWidget);
    expect(find.byKey(const ValueKey('wb_${AwbMode.shade}')), findsNothing, reason: 'fake camera lacks shade');
    expect(find.byKey(const Key('wb_kelvin')), findsNothing, reason: 'no CCT support reported');
    await tapVisible(tester, find.byKey(const ValueKey('wb_${AwbMode.daylight}')));
    expect(service.settingsUpdates.last, {'awbMode': AwbMode.daylight, 'kelvin': null});
  });

  testWidgets('tap on preview focuses at that normalized point; reset returns to AF', (tester) async {
    final (service, _) = await pump(tester);
    final r = previewRect(tester);
    await tester.tapAt(Offset(r.left + r.width * 0.25, r.top + r.height * 0.75));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'focusAt:0.25,0.75');
    expect(find.byKey(const Key('focusIndicator')), findsOneWidget);
    await tester.tap(find.byKey(const Key('resetFocus')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'resetFocus');
    expect(find.byKey(const Key('focusIndicator')), findsNothing);
  });

  testWidgets('long press focuses and locks AE/AF', (tester) async {
    final (service, _) = await pump(tester);
    await tester.longPressAt(previewRect(tester).center);
    await tester.pumpAndSettle();
    expect(service.settings.aeAfLock, isTrue);
    expect(find.text('AE/AF LOCK'), findsOneWidget);
  });

  testWidgets('tapping to focus with an unlocked overlay does not move the overlay', (tester) async {
    final (service, _) = await pump(tester, ref: reference);
    final overlay = find.byKey(const Key('referenceOverlayImage'));
    final before = tester.getRect(overlay);
    await tester.tapAt(previewRect(tester).center + const Offset(30, 30));
    await tester.pumpAndSettle();
    expect(service.calls.last, startsWith('focusAt:'));
    expect(tester.getRect(overlay), before);
  });

  testWidgets('pinch zooms the camera when there is no overlay', (tester) async {
    final (service, _) = await pump(tester);
    final c = previewRect(tester).center;
    final a = await tester.startGesture(c - const Offset(40, 0), pointer: 1);
    final b = await tester.startGesture(c + const Offset(40, 0), pointer: 2);
    for (var i = 1; i <= 8; i++) {
      await a.moveTo(c - Offset(40.0 + i * 10, 0));
      await b.moveTo(c + Offset(40.0 + i * 10, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(service.settings.zoomRatio, greaterThan(1.5));
  });

  testWidgets('pinch scales the overlay (not the camera) while the overlay is unlocked', (tester) async {
    final (service, _) = await pump(tester, ref: reference);
    final c = previewRect(tester).center;
    final a = await tester.startGesture(c - const Offset(40, 0), pointer: 1);
    final b = await tester.startGesture(c + const Offset(40, 0), pointer: 2);
    for (var i = 1; i <= 8; i++) {
      await a.moveTo(c - Offset(40.0 + i * 10, 0));
      await b.moveTo(c + Offset(40.0 + i * 10, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(service.settingsUpdates.where((u) => u.containsKey('zoomRatio')), isEmpty);
  });

  testWidgets('zoom presets come from the camera range', (tester) async {
    final (service, _) = await pump(tester);
    expect(find.byKey(const ValueKey('zoom_0.6')), findsOneWidget);
    expect(find.byKey(const ValueKey('zoom_10.0')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('zoom_2.0')));
    await tester.pumpAndSettle();
    expect(service.settings.zoomRatio, 2.0);
  });

  test('zoom slider maps positions on a log scale, in 0.1x steps, snapping to lens marks', () {
    const min = 0.6, max = 10.0;
    final marks = [0.6, 1.0, 2.0, 3.0, 5.0, 10.0];
    expect(ZoomBar.zoomFor(0, min, max, marks), min);
    expect(ZoomBar.zoomFor(1, min, max, marks), max);
    // Every 0.1x value between marks is reachable, e.g. 1.5x and 2.5x.
    for (final z in [1.5, 2.5, 4.2, 7.7]) {
      expect(ZoomBar.zoomFor(ZoomBar.positionFor(z, min, max), min, max, marks), closeTo(z, 1e-9));
    }
    // Just next to a mark snaps onto it.
    final near2 = ZoomBar.positionFor(2.0, min, max) + ZoomBar.snapDistance * 0.8;
    expect(ZoomBar.zoomFor(near2, min, max, marks), 2.0);
    // Log scale: 0.6->1x takes the same share of the track as 3->5x.
    final low = ZoomBar.positionFor(1.0, min, max) - ZoomBar.positionFor(0.6, min, max);
    final high = ZoomBar.positionFor(5.0, min, max) - ZoomBar.positionFor(3.0, min, max);
    expect(low, closeTo(high, 1e-9));
  });

  testWidgets('dragging the zoom slider sets in-between zoom values like 2.5x', (tester) async {
    final (service, _) = await pump(tester);
    final slider = find.byKey(const Key('zoomSlider'));
    final box = tester.getRect(slider);
    // The track spans the slider minus its 14 px inset on each side.
    Offset at(double z) => Offset(box.left + 14 + (box.width - 28) * ZoomBar.positionFor(z, 0.6, 10.0), box.center.dy);
    final g = await tester.startGesture(at(1.0));
    await g.moveTo(at(2.5));
    await tester.pump();
    expect(find.text('2.5×'), findsWidgets);
    await g.up();
    await tester.pumpAndSettle();
    expect(service.settings.zoomRatio, closeTo(2.5, 0.051));
  });

  testWidgets('zoom slider is an adjustable control for TalkBack', (tester) async {
    final handle = tester.ensureSemantics();
    final (service, _) = await pump(tester);
    final node = find.bySemanticsLabel('Zoom');
    expect(
      tester.getSemantics(node),
      matchesSemantics(
        label: 'Zoom',
        value: '1×',
        increasedValue: '1.1×',
        decreasedValue: '0.9×',
        isSlider: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    tester.semantics.performAction(find.semantics.byLabel('Zoom'), SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(service.settings.zoomRatio, closeTo(1.1, 1e-9));
    handle.dispose();
  });

  testWidgets('pinch zoom moves the slider and its value', (tester) async {
    final (service, _) = await pump(tester);
    final c = previewRect(tester).center;
    final a = await tester.startGesture(c - const Offset(40, 0), pointer: 1);
    final b = await tester.startGesture(c + const Offset(40, 0), pointer: 2);
    for (var i = 1; i <= 8; i++) {
      await a.moveTo(c - Offset(40.0 + i * 10, 0));
      await b.moveTo(c + Offset(40.0 + i * 10, 0));
      await tester.pump();
    }
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    final slider = tester.widget<Slider>(find.byKey(const Key('zoomSlider')));
    expect(slider.value, closeTo(ZoomBar.positionFor(service.settings.zoomRatio, 0.6, 10.0), 1e-6));
    expect(tester.widget<Text>(find.byKey(const Key('zoomValue'))).data, CameraFormat.zoom(service.settings.zoomRatio));
  });

  testWidgets('flash cycles through supported modes; hidden on a camera without flash', (tester) async {
    final (service, _) = await pump(tester);
    await tester.tap(find.byKey(const Key('flashButton')));
    await tester.pumpAndSettle();
    // Fake back camera has no AUTO/ALWAYS flash AE modes, so the cycle is off → torch.
    expect(service.settings.flash, FlashSetting.torch);
    await tester.tap(find.byKey(const Key('switchCamera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flashButton')), findsNothing);
  });

  testWidgets('grid choice draws the guide and is remembered', (tester) async {
    final (_, prefs) = await pump(tester);
    await tester.tap(find.byKey(const Key('settingsToggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gridType_thirds')));
    await tester.pumpAndSettle();
    expect(prefs.grid, GridType.thirds);
    expect(find.byKey(const ValueKey('grid_thirds')), findsOneWidget);
  });

  testWidgets('resolution choices come from the camera, including high-res sizes', (tester) async {
    final (service, _) = await pump(tester);
    await tester.tap(find.byKey(const Key('settingsToggle')));
    await tester.pumpAndSettle();
    expect(find.text('49.9 MP HR · Max'), findsOneWidget);
    expect(find.byKey(const Key('resolutionNote')), findsOneWidget);
    expect(find.text('3.1 MP'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('res_8160x6120')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:0:4:3:8160x6120');
    expect(find.text('8160 × 6120 · 49.9 MP'), findsOneWidget);
  });

  testWidgets('without high-res sizes the largest standard size is labelled Max', (tester) async {
    final noHr = CameraInfo.fromMap({
      'id': '0',
      'facing': 'back',
      'sensorOrientation': 90,
      'equivalentFocalLengthMm': 23.0,
      'jpegSizes': [
        [4080, 3060],
        [4000, 3000],
        [1920, 1440],
        [1440, 1080],
      ],
      'previewSizes': [
        [1440, 1080],
      ],
    });
    await pump(tester, svc: FakeCameraService(cameras: [noHr, FakeCameraService.frontCamera()]));
    await tester.tap(find.byKey(const Key('settingsToggle')));
    await tester.pumpAndSettle();
    expect(find.text('12.5 MP · Max'), findsOneWidget);
    expect(find.text('12.0 MP'), findsOneWidget);
  });

  testWidgets('a size picked on one camera does not carry over to another', (tester) async {
    final (service, _) = await pump(tester);
    await tester.tap(find.byKey(const Key('settingsToggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('res_2048x1536')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:0:4:3:2048x1536');
    await tester.tap(find.byKey(const Key('switchCamera')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:1:4:3');
    await tester.tap(find.byKey(const Key('switchCamera')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:0:4:3');
  });

  testWidgets('a selected choice beyond the row edge is scrolled into view', (tester) async {
    final (_, prefs) = await pump(tester);
    prefs.grid = GridType.golden;
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settingsToggle')));
    await tester.pumpAndSettle();
    final pill = tester.getRect(find.byKey(const ValueKey('gridType_golden')));
    final screenWidth = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(pill.left, greaterThanOrEqualTo(0));
    expect(pill.right, lessThanOrEqualTo(screenWidth));
  });

  testWidgets('self-timer counts down on screen, then captures', (tester) async {
    final (service, prefs) = await pump(tester);
    prefs.timerSeconds = 3;
    await tester.pump();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    expect(find.byKey(const Key('countdown')), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 200));
    expect(service.calls.where((c) => c == 'capture'), hasLength(1));
    expect(find.textContaining('Saved to Pictures/PoseCam'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('pressing the shutter during the countdown cancels it', (tester) async {
    final (service, prefs) = await pump(tester);
    prefs.timerSeconds = 10;
    await tester.pump();
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    expect(find.byKey(const Key('countdown')), findsNothing);
    await tester.pump(const Duration(seconds: 12));
    expect(service.calls.where((c) => c == 'capture'), isEmpty);
  });
}
