import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/core/navigation.dart';
import 'package:posecam/core/theme/app_theme.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/camera_screen.dart';
import 'package:posecam/features/camera/widgets/capture_button.dart';

import 'fakes/fake_camera_service.dart';

Future<void> pumpCamera(WidgetTester tester, FakeCameraService service) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: PoseCamTheme.dark(),
      navigatorObservers: [routeObserver],
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CameraScreen(service: service))),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
}

CaptureButton captureButton(WidgetTester tester) =>
    tester.widget<CaptureButton>(find.byKey(const Key('captureButton')));

void main() {
  testWidgets('opens the back camera, shows preview texture and output size', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    expect(find.byType(Texture), findsOneWidget);
    expect(find.text('Back · 24mm'), findsOneWidget);
    expect(find.text('4080 × 3060 · 12.5 MP'), findsOneWidget);
    expect(captureButton(tester).enabled, isTrue);
  });

  testWidgets('capture shows saved confirmation with the real output size', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(service.calls, contains('capture'));
    expect(find.text('Saved to Pictures/PoseCam · 4080×3060'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
  });

  testWidgets('capture failure shows an understandable message', (tester) async {
    final service = FakeCameraService()..captureError = const CameraError(CameraErrorCode.captureFailed, 'x');
    await pumpCamera(tester, service);
    await tester.tap(find.byKey(const Key('captureButton')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(const CameraError(CameraErrorCode.captureFailed).userMessage), findsOneWidget);
    expect(captureButton(tester).enabled, isTrue);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('switch camera opens the front camera', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    await tester.tap(find.byKey(const Key('switchCamera')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:1:4:3');
    expect(find.text('Front · 27mm'), findsOneWidget);
  });

  testWidgets('switch button hidden when only one facing exists', (tester) async {
    final service = FakeCameraService(cameras: [FakeCameraService.backCamera()]);
    await pumpCamera(tester, service);
    expect(find.byKey(const Key('switchCamera')), findsNothing);
  });

  testWidgets('aspect button cycles and reopens with the new output', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    expect(find.text('4:3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('aspectButton')));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:0:16:9');
    expect(find.text('16:9'), findsOneWidget);
    expect(find.text('4080 × 2296 · 9.4 MP'), findsOneWidget);
  });

  testWidgets('permission denied shows grant action that retries', (tester) async {
    final service = FakeCameraService(permission: PermissionStatus.denied, requestResult: PermissionStatus.denied);
    await pumpCamera(tester, service);
    expect(find.text('Grant access'), findsOneWidget);
    expect(captureButton(tester).enabled, isFalse);
    service.requestResult = PermissionStatus.granted;
    await tester.tap(find.text('Grant access'));
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsOneWidget);
    expect(captureButton(tester).enabled, isTrue);
  });

  testWidgets('permanent denial offers system settings', (tester) async {
    final service = FakeCameraService(
      permission: PermissionStatus.denied,
      requestResult: PermissionStatus.permanentlyDenied,
    );
    await pumpCamera(tester, service);
    await tester.tap(find.text('Open settings'));
    expect(service.calls.last, 'openAppSettings');
  });

  testWidgets('camera error shows message and retry recovers', (tester) async {
    final service = FakeCameraService()..openError = const CameraError(CameraErrorCode.cameraInUse, 'busy');
    await pumpCamera(tester, service);
    expect(find.text(const CameraError(CameraErrorCode.cameraInUse).userMessage), findsOneWidget);
    expect(captureButton(tester).enabled, isFalse);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsOneWidget);
  });

  testWidgets('camera is released while covered by another route and reopened after', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    final context = tester.element(find.byType(CameraScreen));
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('covering'))));
    await tester.pumpAndSettle();
    expect(service.calls.last, 'close');
    expect(service.openCameraId, isNull);

    Navigator.of(tester.element(find.text('covering'))).pop();
    await tester.pumpAndSettle();
    expect(service.calls.last, 'open:0:4:3');
    expect(find.byType(Texture), findsOneWidget);
  });

  testWidgets('leaving the camera screen releases the camera', (tester) async {
    final service = FakeCameraService();
    await pumpCamera(tester, service);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(CameraScreen), findsNothing);
    expect(service.calls.last, 'close');
    expect(service.openCameraId, isNull);
  });
}
