import 'dart:ui' show Size;

enum CameraFacing {
  back,
  front,
  external;

  static CameraFacing fromWire(Object? v) =>
      CameraFacing.values.firstWhere((e) => e.name == v, orElse: () => CameraFacing.back);
}

enum CaptureAspect {
  ratio4x3('4:3'),
  ratio16x9('16:9'),
  ratio1x1('1:1'),
  sensor('sensor');

  const CaptureAspect(this.wire);
  final String wire;

  static CaptureAspect fromWire(Object? v) =>
      CaptureAspect.values.firstWhere((e) => e.wire == v, orElse: () => CaptureAspect.ratio4x3);
}

enum PermissionStatus {
  granted,
  denied,
  permanentlyDenied;

  static PermissionStatus fromWire(Object? v) =>
      PermissionStatus.values.firstWhere((e) => e.name == v, orElse: () => PermissionStatus.denied);
}

Size? _size(Object? v) {
  if (v is List && v.length == 2) return Size((v[0] as num).toDouble(), (v[1] as num).toDouble());
  return null;
}

List<Size> _sizes(Object? v) => [for (final s in (v as List? ?? const [])) ?_size(s)];

List<int> _ints(Object? v) => [for (final i in (v as List? ?? const [])) (i as num).toInt()];

/// One camera's hardware capabilities, as reported by CameraCharacteristics on the device.
class CameraInfo {
  CameraInfo({
    required this.id,
    required this.facing,
    required this.sensorOrientation,
    required this.hardwareLevel,
    required this.isLogicalMultiCamera,
    required this.physicalCameraIds,
    required this.pixelArraySize,
    required this.focalLengthsMm,
    required this.equivalentFocalLengthMm,
    required this.jpegSizes,
    required this.jpegHighResolutionSizes,
    required this.previewSizes,
    required this.supportsRaw,
    required this.supportsManualSensor,
    required this.supportsManualPostProcessing,
    required this.isoRange,
    required this.exposureTimeRangeNs,
    required this.exposureCompensationRange,
    required this.exposureCompensationStep,
    required this.minFocusDistanceDiopters,
    required this.afModes,
    required this.awbModes,
    required this.hasFlash,
    required this.opticalStabilizationModes,
    required this.zoomRatioRange,
    required this.maxDigitalZoom,
    required this.maxAfRegions,
  });

  factory CameraInfo.fromMap(Map<Object?, Object?> m) {
    List<num>? pair(Object? v) => v is List && v.length == 2 ? [v[0] as num, v[1] as num] : null;
    return CameraInfo(
      id: m['id'] as String,
      facing: CameraFacing.fromWire(m['facing']),
      sensorOrientation: (m['sensorOrientation'] as num?)?.toInt() ?? 0,
      hardwareLevel: m['hardwareLevel'] as String? ?? 'unknown',
      isLogicalMultiCamera: m['isLogicalMultiCamera'] == true,
      physicalCameraIds: [for (final id in (m['physicalCameraIds'] as List? ?? const [])) id as String],
      pixelArraySize: _size(m['pixelArraySize']),
      focalLengthsMm: [for (final f in (m['focalLengthsMm'] as List? ?? const [])) (f as num).toDouble()],
      equivalentFocalLengthMm: (m['equivalentFocalLengthMm'] as num?)?.toDouble(),
      jpegSizes: _sizes(m['jpegSizes']),
      jpegHighResolutionSizes: _sizes(m['jpegHighResolutionSizes']),
      previewSizes: _sizes(m['previewSizes']),
      supportsRaw: m['supportsRaw'] == true,
      supportsManualSensor: m['supportsManualSensor'] == true,
      supportsManualPostProcessing: m['supportsManualPostProcessing'] == true,
      isoRange: pair(m['isoRange'])?.map((e) => e.toInt()).toList(),
      exposureTimeRangeNs: pair(m['exposureTimeRangeNs'])?.map((e) => e.toInt()).toList(),
      exposureCompensationRange: pair(m['exposureCompensationRange'])?.map((e) => e.toInt()).toList(),
      exposureCompensationStep: (m['exposureCompensationStep'] as num?)?.toDouble(),
      minFocusDistanceDiopters: (m['minFocusDistanceDiopters'] as num?)?.toDouble() ?? 0,
      afModes: _ints(m['afModes']),
      awbModes: _ints(m['awbModes']),
      hasFlash: m['hasFlash'] == true,
      opticalStabilizationModes: _ints(m['opticalStabilizationModes']),
      zoomRatioRange: pair(m['zoomRatioRange'])?.map((e) => e.toDouble()).toList(),
      maxDigitalZoom: (m['maxDigitalZoom'] as num?)?.toDouble() ?? 1,
      maxAfRegions: (m['maxAfRegions'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final CameraFacing facing;
  final int sensorOrientation;
  final String hardwareLevel;
  final bool isLogicalMultiCamera;
  final List<String> physicalCameraIds;
  final Size? pixelArraySize;
  final List<double> focalLengthsMm;
  final double? equivalentFocalLengthMm;
  final List<Size> jpegSizes;
  final List<Size> jpegHighResolutionSizes;
  final List<Size> previewSizes;
  final bool supportsRaw;
  final bool supportsManualSensor;
  final bool supportsManualPostProcessing;
  final List<int>? isoRange;
  final List<int>? exposureTimeRangeNs;
  final List<int>? exposureCompensationRange;
  final double? exposureCompensationStep;
  final double minFocusDistanceDiopters;
  final List<int> afModes;
  final List<int> awbModes;
  final bool hasFlash;
  final List<int> opticalStabilizationModes;
  final List<double>? zoomRatioRange;
  final double maxDigitalZoom;
  final int maxAfRegions;

  /// Largest JPEG output in megapixels (guaranteed-stream sizes only).
  double get maxJpegMegapixels {
    if (jpegSizes.isEmpty) return 0;
    final largest = jpegSizes.map((s) => s.width * s.height).reduce((a, b) => a > b ? a : b);
    return largest / 1e6;
  }
}

/// Result of opening a camera: what the native engine actually configured.
class CameraOpenInfo {
  const CameraOpenInfo({
    required this.cameraId,
    required this.aspect,
    required this.textureId,
    required this.previewSize,
    required this.stillSize,
    required this.sensorOrientation,
    required this.facing,
    required this.handlesCropAndRotation,
  });

  factory CameraOpenInfo.fromMap(Map<Object?, Object?> m) => CameraOpenInfo(
        cameraId: m['cameraId'] as String,
        aspect: CaptureAspect.fromWire(m['aspect']),
        textureId: (m['textureId'] as num).toInt(),
        previewSize: Size((m['previewWidth'] as num).toDouble(), (m['previewHeight'] as num).toDouble()),
        stillSize: Size((m['stillWidth'] as num).toDouble(), (m['stillHeight'] as num).toDouble()),
        sensorOrientation: (m['sensorOrientation'] as num).toInt(),
        facing: CameraFacing.fromWire(m['facing']),
        handlesCropAndRotation: m['handlesCropAndRotation'] == true,
      );

  final String cameraId;
  final CaptureAspect aspect;
  final int textureId;

  /// Preview buffer size in sensor orientation (usually landscape).
  final Size previewSize;

  /// Still JPEG size in sensor orientation.
  final Size stillSize;
  final int sensorOrientation;
  final CameraFacing facing;

  /// True when Flutter applies the producer's rotation/mirroring itself (SurfaceTexture backend).
  final bool handlesCropAndRotation;
}

class CaptureResult {
  const CaptureResult({
    required this.uri,
    required this.displayName,
    required this.width,
    required this.height,
    required this.sizeBytes,
    required this.jpegOrientation,
    required this.exifOrientation,
  });

  factory CaptureResult.fromMap(Map<Object?, Object?> m) => CaptureResult(
        uri: m['uri'] as String,
        displayName: m['displayName'] as String,
        width: (m['width'] as num).toInt(),
        height: (m['height'] as num).toInt(),
        sizeBytes: (m['sizeBytes'] as num).toInt(),
        jpegOrientation: (m['jpegOrientation'] as num?)?.toInt() ?? 0,
        exifOrientation: (m['exifOrientation'] as num?)?.toInt() ?? 0,
      );

  final String uri;
  final String displayName;

  /// Pixel dimensions of the encoded JPEG as delivered by the camera.
  final int width;
  final int height;
  final int sizeBytes;
  final int jpegOrientation;
  final int exifOrientation;
}

/// Events pushed from the native engine.
sealed class CameraEvent {
  const CameraEvent();

  static CameraEvent? fromMap(Map<Object?, Object?> m) => switch (m['event']) {
        'state' => CameraStateEvent(
            m['state'] as String,
            m['info'] is Map ? CameraOpenInfo.fromMap(m['info'] as Map<Object?, Object?>) : null,
          ),
        'error' => CameraErrorEvent(m['code'] as String? ?? 'unknown', m['message'] as String?),
        'orientation' => CameraOrientationEvent((m['degrees'] as num).toInt()),
        'captureStarted' => const CaptureStartedEvent(),
        'captureCompleted' => CaptureCompletedEvent(CaptureResult.fromMap(m)),
        _ => null,
      };
}

class CameraStateEvent extends CameraEvent {
  const CameraStateEvent(this.state, this.info);

  /// closed | opening | previewing | capturing | error
  final String state;
  final CameraOpenInfo? info;
}

class CameraErrorEvent extends CameraEvent {
  const CameraErrorEvent(this.code, this.message);
  final String code;
  final String? message;
}

class CameraOrientationEvent extends CameraEvent {
  const CameraOrientationEvent(this.degrees);
  final int degrees;
}

class CaptureStartedEvent extends CameraEvent {
  const CaptureStartedEvent();
}

class CaptureCompletedEvent extends CameraEvent {
  const CaptureCompletedEvent(this.result);
  final CaptureResult result;
}
