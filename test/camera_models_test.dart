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
    test('SurfaceTexture backend needs no extra rotation or mirroring', () {
      final t = PreviewTransform.of(_info(sensor: 90, facing: CameraFacing.front, handles: true));
      expect(t.quarterTurns, 0);
      expect(t.mirror, isFalse);
      expect(t.displaySize, const Size(1080, 1440));
    });

    test('ImageReader backend rotates back camera by sensor orientation', () {
      final t = PreviewTransform.of(_info(sensor: 90, facing: CameraFacing.back, handles: false));
      expect(t.quarterTurns, 1);
      expect(t.mirror, isFalse);
      expect(t.aspectRatio, closeTo(0.75, 1e-9));
    });

    test('ImageReader backend rotates and mirrors front camera', () {
      final t = PreviewTransform.of(_info(sensor: 270, facing: CameraFacing.front, handles: false));
      expect(t.quarterTurns, 3);
      expect(t.mirror, isTrue);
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
    final done = CameraEvent.fromMap({
      'event': 'captureCompleted',
      'uri': 'content://media/1',
      'displayName': 'PoseCam_20261202_221530.jpg',
      'width': 4080,
      'height': 3060,
      'sizeBytes': 5000000,
      'jpegOrientation': 90,
      'exifOrientation': 6,
    }) as CaptureCompletedEvent;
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
