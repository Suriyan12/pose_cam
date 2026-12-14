import 'dart:async';

import 'package:flutter/foundation.dart';

import '../camera/camera_models.dart';
import '../camera/camera_service.dart';
import '../camera/overlay/overlay_controller.dart';
import '../reference/reference_service.dart';
import 'pose_matcher.dart';
import 'pose_models.dart';
import 'pose_service.dart';

enum PoseMatchStatus {
  /// Pose match is turned off.
  off,

  /// Reading the pose in the reference image.
  loadingReference,

  /// The reference image shows no person (or no torso) to match.
  noReferencePose,

  /// The reference image couldn't be analysed.
  referenceFailed,

  /// Waiting for the camera (closed, or opened without the analysis stream).
  waitingForCamera,

  /// The camera sees no person.
  noPerson,

  /// Today's free pose-match sessions are used up (free version).
  locked,

  /// Live score available in [PoseController.match].
  matching,
}

/// Live pose matching between the reference image and the camera.
///
/// The reference pose is detected once per image (cached for the app session). The live pose
/// comes from the camera's analysis stream as [PoseEvent]s; detection runs natively only while
/// there is a reference pose to compare with. Everything here is drawn on screen only and never
/// reaches the capture pipeline.
class PoseController extends ChangeNotifier {
  PoseController({
    required this._camera,
    required this._overlay,
    required this.reference,
    this._poseService = const PoseService(),
    this._enabled = true,
    this._showSkeleton = true,
    this.startSession,
  }) {
    _events = _camera.events.listen(_onEvent, onError: (Object e) => debugPrint('pose event error: $e'));
    _overlay.addListener(_recompute);
    if (_enabled) _loadReference();
  }

  /// Detected reference poses by image path, for this app session.
  @visibleForTesting
  static final cache = <String, Pose?>{};

  /// Weight of the newest frame in the smoothed score and landmarks (higher = snappier).
  static const scoreSmoothing = 0.35;
  static const landmarkSmoothing = 0.5;

  final CameraService _camera;
  final OverlayController _overlay;
  final PoseService _poseService;
  final ReferenceImage reference;
  StreamSubscription<CameraEvent>? _events;

  /// Asked once per camera visit, when matching could start; false = locked (free version
  /// with today's sessions used up). Null = always allowed.
  final bool Function()? startSession;
  bool _sessionStarted = false;
  bool _locked = false;

  bool _enabled;
  bool _showSkeleton;
  bool _sessionHasAnalysis = false;
  bool _detecting = false;
  bool _disposed = false;
  bool _loading = false;
  bool _referenceFailed = false;
  bool _referenceLoaded = false;
  Pose? _referencePose;
  Pose? _live;
  PoseMatch? _match;
  double? _smoothedScore;
  double _previewAspect = 3 / 4;

  bool get enabled => _enabled;
  bool get showSkeleton => _showSkeleton;
  Pose? get referencePose => _referencePose;
  Pose? get livePose => _live;
  PoseMatch? get match => _match;

  /// Smoothed 0..100 score for display (null while not matching).
  double? get score => status == PoseMatchStatus.matching ? _smoothedScore : null;

  PoseMatchStatus get status {
    if (!_enabled) return PoseMatchStatus.off;
    if (_loading || !_referenceLoaded && !_referenceFailed) return PoseMatchStatus.loadingReference;
    if (_referenceFailed) return PoseMatchStatus.referenceFailed;
    if (_referencePose == null || placedReference()?.torsoLength == null) return PoseMatchStatus.noReferencePose;
    if (_locked) return PoseMatchStatus.locked;
    if (!_sessionHasAnalysis) return PoseMatchStatus.waitingForCamera;
    if (_match == null) return PoseMatchStatus.noPerson;
    return PoseMatchStatus.matching;
  }

  set enabled(bool value) {
    if (value == _enabled) return;
    _enabled = value;
    if (value && !_referenceLoaded && !_loading) _loadReference();
    _resetLive();
    _syncDetection();
    _notify();
  }

  set showSkeleton(bool value) {
    if (value == _showSkeleton) return;
    _showSkeleton = value;
    _notify();
  }

  /// The preview's width / height (the space both poses are compared in).
  set previewAspect(double value) {
    if (value <= 0 || value == _previewAspect) return;
    _previewAspect = value;
    _recompute();
  }

  double get previewAspect => _previewAspect;

  /// Called when the camera opens/closes: whether the session has the analysis stream.
  void onCameraSession(CameraOpenInfo? info) {
    final has = info?.poseAnalysis ?? false;
    if (has == _sessionHasAnalysis) return;
    _sessionHasAnalysis = has;
    if (!has) _resetLive();
    _syncDetection();
    _notify();
  }

  /// The reference pose where the overlay currently draws it.
  PlacedPose? placedReference() {
    final pose = _referencePose;
    if (pose == null) return null;
    final t = _overlay.transform;
    return PlacedPose.reference(
      pose,
      previewAspect: _previewAspect,
      imageAspect: reference.aspectRatio,
      offset: t.offset,
      scale: t.scale,
      rotation: t.rotation,
    );
  }

  PlacedPose? placedLive() {
    final pose = _live;
    return pose == null ? null : PlacedPose.live(pose, _previewAspect);
  }

  Future<void> _loadReference() async {
    final path = reference.path;
    if (cache.containsKey(path)) {
      _referencePose = cache[path];
      _referenceLoaded = true;
      _syncDetection();
      _notify();
      return;
    }
    _loading = true;
    _notify();
    try {
      final pose = await _poseService.detectImage(path);
      cache[path] = pose;
      _referencePose = pose;
      _referenceLoaded = true;
    } on Exception catch (e) {
      debugPrint('reference pose detection failed: $e');
      _referenceFailed = true;
    } finally {
      _loading = false;
    }
    if (_disposed) return;
    _syncDetection();
    _notify();
  }

  /// A rewarded ad was watched (or Pro bought): matching may run now.
  void unlock() {
    if (!_locked) return;
    _locked = false;
    _sessionStarted = true;
    _syncDetection();
    _notify();
  }

  void _maybeStartSession() {
    if (_sessionStarted || _disposed || !_enabled || _referencePose == null) return;
    _sessionStarted = true;
    _locked = !(startSession?.call() ?? true);
  }

  void _syncDetection() {
    _maybeStartSession();
    final want = !_disposed && !_locked && _enabled && _sessionHasAnalysis && _referencePose != null;
    if (want == _detecting) return;
    _detecting = want;
    _camera.setPoseDetection(want).catchError((Object e) => debugPrint('setPoseDetection failed: $e'));
  }

  void _onEvent(CameraEvent event) {
    if (event is! PoseEvent || !_detecting) return;
    final next = Pose.fromPacked(event.landmarks);
    _live = next == null ? null : _smooth(_live, next);
    _recompute();
  }

  Pose _smooth(Pose? previous, Pose next) {
    if (previous == null) return next;
    const a = landmarkSmoothing;
    return Pose([
      for (var i = 0; i < Pose.count; i++)
        previous.isVisible(i) && next.isVisible(i)
            ? PoseLandmark(
                previous[i].x + (next[i].x - previous[i].x) * a,
                previous[i].y + (next[i].y - previous[i].y) * a,
                next[i].likelihood,
              )
            : next[i],
    ]);
  }

  void _recompute() {
    final ref = placedReference();
    final live = placedLive();
    final m = ref == null || live == null ? null : PoseMatcher.compare(ref, live);
    _match = m;
    if (m == null) {
      _smoothedScore = null;
    } else {
      final prev = _smoothedScore;
      _smoothedScore = prev == null ? m.score : prev + (m.score - prev) * scoreSmoothing;
    }
    _notify();
  }

  void _resetLive() {
    _live = null;
    _match = null;
    _smoothedScore = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncDetection();
    _events?.cancel();
    _overlay.removeListener(_recompute);
    super.dispose();
  }
}
