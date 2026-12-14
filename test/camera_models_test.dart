import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:posecam/core/errors/camera_error.dart';
import 'package:posecam/features/camera/camera_models.dart';
import 'package:posecam/features/camera/widgets/camera_preview.dart';

CameraOpenInfo _info({required int sensor, required CameraFacing facing, required bool handles}) =>
    CameraOpenInfo.fromMap({
      'cameraId': '0',
      'aspect': '4:3',
      'textureId': 7,
      'previewWidth': 1440,
      'previewHeight': 1080,
      'stillWidth': 4080,
      'stillHeight': 3060,
      'sensorOrientation': sensor,
      'facing': facing.name,
      'handlesCropAndRotation': handles,
    });

void main() {
  group('PreviewTransform', () {
    test('SurfaceTexture backend: no rotation; front un-mirrored (framework mirrors it)', () {
      final front = PreviewTransform.of(_info(sensor: 270, facing: CameraFacing.front, handles: true));
      expect(front.quarterTurns, 0);
      expect(front.mirror, isTrue);
      expect(front.displaySize, const Size(1080, 1440));
      final back = PreviewTransform.of(_info(sensor: 90, facing: CameraFacing.back, handles: true));
      expect(back.mirror, isFalse);
    });

    test('ImageReader backend rotates back camera by sensor orientation', () {
      final t = PreviewTransform.of(_info(sensor: 90, facing: CameraFacing.back, handles: false));
      expect(t.quarterTurns, 1);
      expect(t.mirror, isFalse);
      expect(t.aspectRatio, closeTo(0.75, 1e-9));
    });

    test('ImageReader backend rotates front camera and does not mirror it (preview == photo)', () {
      final t = PreviewTransform.of(_info(sensor: 270, facing: CameraFacing.front, handles: false));
      expect(t.quarterTurns, 3);
      expect(t.mirror, isFalse);
    });
  });

  group('fitPreviewRect', () {
    test('portrait 3:4 preview in a tall box is width-limited and vertically centered', () {
      final r = fitPreviewRect(const Size(400, 800), 3 / 4);
      expect(r.width, 400);
      expect(r.height, closeTo(533.33, 0.01));
      expect(r.top, closeTo(133.33, 0.01));
    });

    test('wide box is height-limited and horizontally centered', () {
      final r = fitPreviewRect(const Size(1000, 400), 3 / 4);
      expect(r.height, 400);
      expect(r.width, 300);
      expect(r.left, 350);
    });

    test('degenerate inputs', () {
      expect(fitPreviewRect(Size.zero, 0.75), Rect.zero);
      expect(fitPreviewRect(const Size(10, 10), 0), Rect.zero);
    });
  });

  test('CameraInfo parses capability map', () {
    final info = CameraInfo.fromMap({
      'id': '0',
      'facing': 'back',
      'sensorOrientation': 90,
      'hardwareLevel': 'full',
      'jpegSizes': [
        [4080, 3060],
        [1920, 1080],
      ],
      'isoRange': [50, 3200],
      'supportsManualSensor': true,
      'zoomRatioRange': [0.6, 10.0],
    });
    expect(info.facing, CameraFacing.back);
    expect(info.jpegSizes.first, const Size(4080, 3060));
    expect(info.maxJpegMegapixels, closeTo(12.48, 0.01));
    expect(info.isoRange, [50, 3200]);
    expect(info.zoomRatioRange, [0.6, 10.0]);
    expect(info.supportsRaw, isFalse);
    expect(info.hasFlash, isFalse);
  });

  test('CameraEvent parses state, error and capture events', () {
    expect(CameraEvent.fromMap({'event': 'state', 'state': 'opening', 'info': null}), isA<CameraStateEvent>());
    final err = CameraEvent.fromMap({'event': 'error', 'code': 'cameraInUse', 'message': 'x'});
    expect(err, isA<CameraErrorEvent>());
    final done =
        CameraEvent.fromMap({
              'event': 'captureCompleted',
              'uri': 'content://media/1',
              'displayName': 'PoseCam_20261202_221530.jpg',
              'width': 4080,
              'height': 3060,
              'sizeBytes': 5000000,
              'jpegOrientation': 90,
              'exifOrientation': 6,
            })
            as CaptureCompletedEvent;
    expect(done.result.width, 4080);
    expect(CameraEvent.fromMap({'event': 'nonsense'}), isNull);
  });

  test('CameraError maps platform codes and has user messages for every code', () {
    final e = CameraError.fromPlatform(PlatformException(code: 'cameraInUse', message: 'busy'));
    expect(e.code, CameraErrorCode.cameraInUse);
    expect(CameraErrorCode.fromWire('doesNotExist'), CameraErrorCode.unknown);
    for (final code in CameraErrorCode.values) {
      expect(CameraError(code).userMessage, isNotEmpty);
    }
  });
}
