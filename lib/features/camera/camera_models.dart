import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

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
    this.aeModes = const [],
    this.supportsIsoPriority = false,
    this.supportsExposurePriority = false,
    this.supportsManualFocus = false,
    this.supportsTapToFocus = false,
    this.supportsTapToMeter = false,
    this.colorTemperatureRange,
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
      aeModes: _ints(m['aeModes']),
      supportsIsoPriority: m['supportsIsoPriority'] == true,
      supportsExposurePriority: m['supportsExposurePriority'] == true,
      supportsManualFocus: m['supportsManualFocus'] == true,
      supportsTapToFocus: m['supportsTapToFocus'] == true,
      supportsTapToMeter: m['supportsTapToMeter'] == true,
      colorTemperatureRange: pair(m['colorTemperatureRange'])?.map((e) => e.toInt()).toList(),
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
  final List<int> aeModes;
  final bool supportsIsoPriority;
  final bool supportsExposurePriority;
  final bool supportsManualFocus;
  final bool supportsTapToFocus;
  final bool supportsTapToMeter;

  /// Kelvin range for manual white balance (Android 16+ CCT), null when unsupported.
  final List<int>? colorTemperatureRange;

  bool get supportsManualIso => supportsManualSensor || supportsIsoPriority;
  bool get supportsManualShutter => supportsManualSensor || supportsExposurePriority;
  bool get supportsExposureCompensation =>
      exposureCompensationRange != null && exposureCompensationStep != null && exposureCompensationStep! > 0;
  bool get supportsZoom => (zoomRatioRange != null && zoomRatioRange![1] > zoomRatioRange![0]) || maxDigitalZoom > 1;
  double get minZoom => zoomRatioRange?[0] ?? 1;
  double get maxZoom => zoomRatioRange?[1] ?? maxDigitalZoom;

  /// AWB presets offered to the user, in display order, that this camera supports.
  List<int> get whiteBalancePresets => [
    for (final m in AwbMode.presetOrder)
      if (m == AwbMode.auto || awbModes.contains(m)) m,
  ];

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
    this.settings = const CameraSettings(),
    this.rawSize,
    this.poseAnalysis = false,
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
    settings: m['settings'] is Map
        ? CameraSettings.fromMap(m['settings'] as Map<Object?, Object?>)
        : const CameraSettings(),
    rawSize: m['rawWidth'] is num && m['rawHeight'] is num
        ? Size((m['rawWidth'] as num).toDouble(), (m['rawHeight'] as num).toDouble())
        : null,
    poseAnalysis: m['poseAnalysis'] == true,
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

  /// Settings the engine applied when the camera opened.
  final CameraSettings settings;

  /// RAW_SENSOR stream size when RAW capture is active in this session, else null.
  final Size? rawSize;

  /// The session includes the small stream used for live pose detection (pose match).
  final bool poseAnalysis;
}

/// Camera2 CONTROL_AWB_MODE values used by PoseCam.
abstract final class AwbMode {
  static const auto = 1;
  static const incandescent = 2;
  static const fluorescent = 3;
  static const daylight = 5;
  static const cloudy = 6;
  static const shade = 8;
  static const presetOrder = [auto, daylight, cloudy, shade, incandescent, fluorescent];

  static String label(int mode) => switch (mode) {
    auto => 'Auto',
    incandescent => 'Incandescent',
    fluorescent => 'Fluorescent',
    daylight => 'Daylight',
    cloudy => 'Cloudy',
    shade => 'Shade',
    _ => 'Mode $mode',
  };
}

enum FocusMode {
  continuous,
  point,
  manual;

  static FocusMode fromWire(Object? v) =>
      FocusMode.values.firstWhere((e) => e.name == v, orElse: () => FocusMode.continuous);
}

enum FlashSetting {
  off,
  auto,
  on,
  torch;

  static FlashSetting fromWire(Object? v) =>
      FlashSetting.values.firstWhere((e) => e.name == v, orElse: () => FlashSetting.off);
}

/// Settings as actually applied by the native engine (never assumed by the UI).
@immutable
class CameraSettings {
  const CameraSettings({
    this.zoomRatio = 1,
    this.evIndex = 0,
    this.iso,
    this.exposureNs,
    this.focusMode = FocusMode.continuous,
    this.focusPoint,
    this.focusDistance,
    this.aeAfLock = false,
    this.awbMode = AwbMode.auto,
    this.kelvin,
    this.flash = FlashSetting.off,
    this.derivedIso,
    this.derivedExposureNs,
    this.aeStrategy = 'auto',
  });

  factory CameraSettings.fromMap(Map<Object?, Object?> m) {
    final px = (m['focusPointX'] as num?)?.toDouble();
    final py = (m['focusPointY'] as num?)?.toDouble();
    return CameraSettings(
      zoomRatio: (m['zoomRatio'] as num?)?.toDouble() ?? 1,
      evIndex: (m['evIndex'] as num?)?.toInt() ?? 0,
      iso: (m['iso'] as num?)?.toInt(),
      exposureNs: (m['exposureNs'] as num?)?.toInt(),
      focusMode: FocusMode.fromWire(m['focusMode']),
      focusPoint: px != null && py != null ? Offset(px, py) : null,
      focusDistance: (m['focusDistance'] as num?)?.toDouble(),
      aeAfLock: m['aeAfLock'] == true,
      awbMode: (m['awbMode'] as num?)?.toInt() ?? AwbMode.auto,
      kelvin: (m['kelvin'] as num?)?.toInt(),
      flash: FlashSetting.fromWire(m['flash']),
      derivedIso: (m['derivedIso'] as num?)?.toInt(),
      derivedExposureNs: (m['derivedExposureNs'] as num?)?.toInt(),
      aeStrategy: m['aeStrategy'] as String? ?? 'auto',
    );
  }

  final double zoomRatio;
  final int evIndex;

  /// User-chosen ISO; null = automatic.
  final int? iso;

  /// User-chosen exposure time in ns; null = automatic.
  final int? exposureNs;
  final FocusMode focusMode;

  /// Normalized tap point (0..1, upright preview) in [FocusMode.point].
  final Offset? focusPoint;

  /// Diopters in [FocusMode.manual] (0 = infinity).
  final double? focusDistance;
  final bool aeAfLock;
  final int awbMode;
  final int? kelvin;
  final FlashSetting flash;

  /// Value frozen by the engine because the camera has no matching AE priority mode,
  /// e.g. manual ISO fixes the shutter at the last auto value.
  final int? derivedIso;
  final int? derivedExposureNs;

  /// auto | iso_priority | exposure_priority | manual
  final String aeStrategy;

  bool get manualExposure => iso != null || exposureNs != null;
}

/// Live values reported by the camera (about 4 Hz) for readouts.
@immutable
class LiveExposure {
  const LiveExposure({this.iso, this.exposureNs, this.focusDistance, this.afState, this.aeState});

  final int? iso;
  final int? exposureNs;
  final double? focusDistance;
  final int? afState;
  final int? aeState;

  /// CONTROL_AF_STATE values.
  bool get focusLocked => afState == 4;
  bool get focusFailed => afState == 5;
  bool get focusScanning => afState == 1 || afState == 3;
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
    this.rawUri,
    this.rawDisplayName,
    this.rawSizeBytes,
    this.rawWidth,
    this.rawHeight,
    this.rawError,
  });

  factory CaptureResult.fromMap(Map<Object?, Object?> m) => CaptureResult(
    uri: m['uri'] as String,
    displayName: m['displayName'] as String,
    width: (m['width'] as num).toInt(),
    height: (m['height'] as num).toInt(),
    sizeBytes: (m['sizeBytes'] as num).toInt(),
    jpegOrientation: (m['jpegOrientation'] as num?)?.toInt() ?? 0,
    exifOrientation: (m['exifOrientation'] as num?)?.toInt() ?? 0,
    rawUri: m['rawUri'] as String?,
    rawDisplayName: m['rawDisplayName'] as String?,
    rawSizeBytes: (m['rawSizeBytes'] as num?)?.toInt(),
    rawWidth: (m['rawWidth'] as num?)?.toInt(),
    rawHeight: (m['rawHeight'] as num?)?.toInt(),
    rawError: m['rawError'] as String?,
  );

  final String uri;
  final String displayName;

  /// Pixel dimensions of the encoded JPEG as delivered by the camera.
  final int width;
  final int height;
  final int sizeBytes;
  final int jpegOrientation;
  final int exifOrientation;

  /// DNG saved next to the JPEG when RAW capture is on.
  final String? rawUri;
  final String? rawDisplayName;
  final int? rawSizeBytes;
  final int? rawWidth;
  final int? rawHeight;

  /// Error code if the JPEG was saved but the DNG could not be.
  final String? rawError;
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
    'exposure' => ExposureEvent(
      LiveExposure(
        iso: (m['iso'] as num?)?.toInt(),
        exposureNs: (m['exposureNs'] as num?)?.toInt(),
        focusDistance: (m['focusDistance'] as num?)?.toDouble(),
        afState: (m['afState'] as num?)?.toInt(),
        aeState: (m['aeState'] as num?)?.toInt(),
      ),
    ),
    'pose' => PoseEvent(m['landmarks'] as List<Object?>?),
    'warning' => CameraWarningEvent(m['code'] as String? ?? 'warning', m['message'] as String? ?? ''),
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

class ExposureEvent extends CameraEvent {
  const ExposureEvent(this.exposure);
  final LiveExposure exposure;
}

/// Live pose landmarks from the analysis stream: packed [x, y, likelihood] triples in the
/// upright preview frame, or null when no person is in view.
class PoseEvent extends CameraEvent {
  const PoseEvent(this.landmarks);
  final List<Object?>? landmarks;
}

class CameraWarningEvent extends CameraEvent {
  const CameraWarningEvent(this.code, this.message);
  final String code;
  final String message;
}
