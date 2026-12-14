# PoseCam — Technical Plan & Architecture

Status: Phase 11 complete (native Camera2 engine, camera screen, reference overlay,
professional controls, gallery/storage, RAW/DNG, design system and polish, zoom slider, live pose
match). This document is the living architecture
reference; sections are updated as each phase lands. Test evidence: docs/VERIFICATION.md.

---

## 1. Current project assessment (2026-12-02)

| Item | Finding |
|---|---|
| Project directory | `D:\photo_pose_app` was **empty** (not a git repo). Initialized with `flutter create --platforms android`. Nothing pre-existing was overwritten. |
| Flutter / Dart | Flutter 3.44.2 stable, Dart 3.12.2 |
| JDK | OpenJDK 21.0.10 (Android Studio JBR) — compatible with AGP 9 |
| Android Gradle Plugin | 9.0.1 (from template) |
| Kotlin Gradle Plugin | 2.3.20 |
| Gradle | 9.1.0 |
| Android SDK | platforms 34, 35, 36, 36.1; build-tools 36.0/36.1/37.0; NDK 28.2 |
| Flutter defaults | compileSdk 36, targetSdk 36, minSdk 24 |
| Licenses | Main `android-sdk-license` accepted (builds work). `flutter doctor` reports *some* optional licenses unaccepted — not blocking. |
| Devices | **No physical device attached.** One AVD: `Pixel_8_Pro` (API 37, x86_64, back camera = virtual scene, front = emulated). |
| Existing dependencies | Template only (`cupertino_icons`, `flutter_lints`). No conflicts. |

**Consequence of the device situation:** the emulator can verify the Camera2
pipeline end-to-end (enumeration, preview, still capture, MediaStore saving,
lifecycle), but its HAL is a software camera. It **cannot** validate image
quality, real lens enumeration, manual ISO/shutter on real sensors, RAW, flash, or
OEM behaviour. Those rows of the verification report will stay
"implemented but not tested" until a real device is connected over USB/Wi‑Fi adb.

---

## 2. Recommended architecture

```
┌───────────────────────── Flutter (Dart) ──────────────────────────┐
│ features/home      features/camera            features/settings   │
│                    ├─ camera_screen (UI)                          │
│                    ├─ camera_controller (ChangeNotifier state)    │
│                    ├─ reference_overlay (gestures, Matrix4)       │
│                    └─ camera_service ── MethodChannel  posecam/camera
│                                      └─ EventChannel   posecam/camera/events
│                                      └─ Texture(textureId)        │
└───────────────────────────────┬───────────────────────────────────┘
                                │ platform channels + SurfaceProducer
┌───────────────────────────────▼───────── Kotlin (native) ─────────┐
│ CameraPlugin        – channel handler, arg validation, threading  │
│ CameraEngine        – single owner of CameraDevice + session      │
│                       state machine; one session at a time        │
│ CameraCapabilities  – CameraCharacteristics → capability model    │
│ CaptureRequestFactory – builds preview/still requests from        │
│                       validated CameraSettings                    │
│ StillCapture        – AF/AE precapture sequence, JPEG/DNG readers │
│ MediaSaver          – MediaStore (Pictures/PoseCam), IS_PENDING   │
│ ReferenceImageStore – system photo picker + downsampled copy      │
│ OrientationTracker  – device rotation → JPEG_ORIENTATION          │
└───────────────────────────────┬───────────────────────────────────┘
                                ▼
                     android.hardware.camera2 → HAL → sensor
```

Key decisions:

1. **No third-party camera plugin.** The `camera` / CameraX plugins abstract away
   exactly the controls PoseCam needs (manual sensor, RAW, physical cameras). The
   engine is written directly against Camera2, in-app (not as a separate plugin
   package — one consumer, no need for the extra packaging).
2. **Preview via `TextureRegistry.createSurfaceProducer()`** (Flutter's current
   recommended API for camera-like producers; works with Impeller). Flutter renders
   it with a `Texture` widget, so Flutter overlays and gestures work normally — no
   PlatformView.
3. **State management: plain `ChangeNotifier` + `ListenableBuilder`.** The state
   graph is small (one camera, one overlay); a state library adds no value.
4. **minSdk 29 (Android 10).** Rationale: scoped storage + `MediaStore.RELATIVE_PATH`
   + `IS_PENDING` exist natively, so **no storage permission at all** is needed on
   any supported version; `SessionConfiguration`/`OutputConfiguration` (API 28) are
   available. Cost: drops Android 7–9 (small and shrinking share). Features newer
   than 29 are gated at runtime (`CONTROL_ZOOM_RATIO` API 30, extended session
   queries API 35, CCT white balance API 36).
5. **What-you-see-is-what-you-get framing.** The preview stream is configured with
   the **same aspect ratio as the selected still output**, and the preview is shown
   *contained* (letterboxed) in that aspect by default. This keeps the reference
   overlay aligned with the actual captured field of view. A "fill screen" option
   may crop the preview; when active, the UI marks the capture frame.
6. **Reference overlay is pure Flutter**, positioned relative to the preview
   rectangle. The native capture path never sees it, so it cannot be composited.

---

## 3. Dependencies

### Dart (pub)
| Package | Version | Why |
|---|---|---|
| `flutter` SDK | 3.44.2 | — |
| `shared_preferences` | ^2.5.6 | Persist user settings (grid, default opacity, format). Official Flutter package. |
| `flutter_lints` (dev) | ^6.0.0 | Static analysis |
| `integration_test` (dev, SDK) | SDK | On-device end-to-end tests |

Deliberately **not** used: `camera`, `image_picker`, `permission_handler`,
`path_provider`, state-management packages. Each is replaced by a few lines of
native code we already own (photo picker, permission request, app dirs), avoiding
transitive permissions and version churn.

### Android (Gradle)
| Artifact | Version | Why |
|---|---|---|
| `androidx.core:core-ktx` | 1.18.0 | ContextCompat, permission helpers (1.19.x requires compileSdk 37 + AGP 9.1) |
| `androidx.activity:activity-ktx` | 1.13.0 | `PickVisualMedia` (system photo picker with backport), permission result APIs |
| `androidx.exifinterface:exifinterface` | 1.4.2 | Read reference-image orientation; tag saved JPEGs without re-encoding |
| `org.jetbrains.kotlinx:kotlinx-coroutines-android` | 1.11.0 | Structured background work (saving, decoding) |
| `junit:junit` (test) | 4.13.2 | JVM unit tests for pure Kotlin logic |

All versions are the latest stable releases compatible with AGP 9.0.1 /
Kotlin 2.3.20 / compileSdk 36.

---

## 4. Native Camera2 integration design

### 4.1 Threading
- `cameraThread` (HandlerThread): all `CameraDevice`, session and capture callbacks.
- `ioDispatcher` (coroutines): JPEG/DNG writing, MediaStore inserts, bitmap decoding.
- Main thread: only channel replies/events (posted from the other threads).
- The engine is a strict state machine:
  `CLOSED → OPENING → OPENED → CONFIGURING → PREVIEWING ⇄ CAPTURING → CLOSING → CLOSED`,
  with `ERROR(code)`. Every command is validated against the current state; a
  second `open` while open is rejected/serialized, so **duplicate sessions are
  impossible by construction**.

### 4.2 Camera discovery
- Iterate `cameraIdList`; for each read `LENS_FACING`, `LENS_INFO_AVAILABLE_FOCAL_LENGTHS`,
  `SENSOR_INFO_PHYSICAL_SIZE`, `SENSOR_INFO_PIXEL_ARRAY_SIZE`,
  `REQUEST_AVAILABLE_CAPABILITIES`, `INFO_SUPPORTED_HARDWARE_LEVEL`,
  `physicalCameraIds` (logical multi-camera).
- Compute 35mm-equivalent focal length per lens → labels like `0.6×`, `1×`, `3×`.
- Lens strategy: prefer the **logical** back camera and drive lens changes through
  `CONTROL_ZOOM_RATIO` (API 30+), which lets the HAL switch physical lenses with
  correct ISP tuning. Standalone lens IDs exposed in `cameraIdList` are offered as
  separate selectable cameras. Physical sub-cameras that the OEM hides are simply
  unavailable to third-party apps — the UI only shows what is enumerated.

### 4.3 Capability model (`CameraCapabilities`)
Built once per camera from `CameraCharacteristics` and sent to Dart as a map:
sensor size, JPEG and RAW output sizes (`StreamConfigurationMap`, including
`getHighResolutionOutputSizes`), ISO range, exposure-time range, EV range/step,
min focus distance + calibration, AF/AE/AWB/flash/OIS/video-stab modes, NR/edge
modes, zoom ratio range (or max digital zoom on <30), `MANUAL_SENSOR`,
`MANUAL_POST_PROCESSING`, `RAW`, `BURST_CAPTURE`, hardware level. **Dart only
renders controls whose capability flag is true.**

### 4.4 Session
Outputs (one `CameraCaptureSession` via `SessionConfiguration`):
1. Preview: the `SurfaceProducer` surface, sized to the largest `SurfaceTexture`
   size ≤ 1920×1440 with the still output's aspect ratio.
2. JPEG `ImageReader` at the selected still size (default = largest JPEG size of
   the chosen aspect; no artificial cap).
3. Optional RAW_SENSOR `ImageReader` (only when RAW is supported **and** enabled).

All three combos are within the guaranteed stream tables
(PRIV preview + JPEG MAXIMUM for every level; + RAW MAXIMUM for RAW-capable
LIMITED/FULL). On API 35+ the combination is additionally checked with
`CameraDeviceSetup.isSessionConfigurationSupported` before creation; on failure
we fall back (drop RAW, then step down preview size) and **tell the user**.

### 4.5 Requests
`CaptureRequestFactory` builds requests from an immutable, validated
`CameraSettings` (focus, exposure, WB, flash, zoom, OIS). Rules:
- Auto exposure: `AE_MODE_ON*` + `AE_EXPOSURE_COMPENSATION`.
- Manual ISO and/or shutter: `AE_MODE_OFF` requires *both*, so the unset one is
  taken from the latest `CaptureResult` (`SENSOR_SENSITIVITY` /
  `SENSOR_EXPOSURE_TIME`) — a sensible continuation of the current exposure.
  `SENSOR_FRAME_DURATION` is set ≥ exposure time. Flash is disabled in manual AE
  (not combinable) and the UI says so.
- Manual focus: `AF_MODE_OFF` + `LENS_FOCUS_DISTANCE` in diopters, only when
  `LENS_INFO_MINIMUM_FOCUS_DISTANCE > 0`.
- Tap-to-focus: map preview point → sensor active-array coordinates (accounting
  for sensor orientation, mirroring and zoom crop) → `AF_REGIONS`/`AE_REGIONS`
  (only if `CONTROL_MAX_REGIONS_* > 0`), then `AF_TRIGGER_START`.
- White balance presets: `CONTROL_AWB_MODE_*` filtered by `AWB_AVAILABLE_MODES`.
  Manual Kelvin: `COLOR_CORRECTION_MODE_CCT` on API 36 where advertised; otherwise
  hidden (an RGGB-gain approximation is possible with `MANUAL_POST_PROCESSING`
  but is device-tuning dependent — decided in Phase 5 after real-device testing).
- Still capture: `TEMPLATE_STILL_CAPTURE`, `NOISE_REDUCTION_MODE_HIGH_QUALITY` and
  `EDGE_MODE_HIGH_QUALITY` when available (these are the HAL's own quality modes,
  not added filters), `JPEG_QUALITY = 100`, `JPEG_ORIENTATION` from device rotation.
- Every value is clamped/validated against the capability ranges before it reaches
  the request; on `CaptureFailure` or session error the previous valid settings are
  restored and the error is reported.

### 4.6 Still-capture sequence
1. If AF is continuous/auto: trigger AF lock and wait for a converged state
   (with timeout).
2. If AE is auto and flash may fire: `AE_PRECAPTURE_TRIGGER_START`, wait for
   `PRECAPTURE`→`CONVERGED/FLASH_REQUIRED` (timeout-guarded).
3. `capture()` still request targeting JPEG (+RAW) readers.
4. JPEG bytes are written **unmodified** to MediaStore (HAL output, HAL EXIF kept —
   no decode/re-encode, no resize, no crop). DNG via `DngCreator` with the matching
   `CaptureResult` and orientation.
5. Unlock AF/AE, resume repeating preview. Emit `captureCompleted(uri, w, h, bytes)`.

### 4.7 Storage (`MediaSaver`)
`MediaStore.Images` insert with `RELATIVE_PATH = Pictures/PoseCam`,
`IS_PENDING = 1` → stream bytes → `IS_PENDING = 0`. Filenames
`PoseCam_yyyyMMdd_HHmmss[_n].jpg|.dng`. Low-storage (`IOException`/`ENOSPC`) and
failed inserts delete the pending row and surface an error. No storage permission
is requested.

### 4.8 Lifecycle
Camera is opened only while the camera screen is visible **and** the app is
resumed. `onPause`/screen lock/navigating away → close session + device and
release readers; resume → reopen with the last settings. `CameraDevice.StateCallback`
errors map to typed codes (`CAMERA_IN_USE`, `MAX_CAMERAS_IN_USE`, `CAMERA_DISABLED`,
`CAMERA_DEVICE`, `CAMERA_SERVICE`, `DISCONNECTED`).

### 4.9 Future AI hook
A pluggable `FrameAnalyzer` interface (Phase 8 doc only, not instantiated in MVP)
would add a small YUV `ImageReader` to the session. Because outputs are assembled
from a list, adding it later does not change the engine's public API.

---

## 5. Flutter ⇄ Kotlin communication design

**MethodChannel `posecam/camera`** (commands, all async, all return typed errors):

| Method | Args | Returns |
|---|---|---|
| `getCameras` | – | list of camera descriptors + capabilities |
| `requestPermission` | – | `granted` / `denied` / `permanentlyDenied` |
| `open` | cameraId, aspect, stillSize?, raw? | `{textureId, previewW, previewH, sensorOrientation, mirrored}` |
| `close` | – | – |
| `updateSettings` | partial settings map | applied settings (as actually applied) |
| `focusAt` | x, y (normalized preview coords) | – |
| `capture` | – | `{uri, rawUri?, width, height, sizeBytes}` |
| `pickReference` | – | local file path of downsampled copy, or null |
| `openInGallery` | uri | – |

**EventChannel `posecam/camera/events`** (state stream):
`stateChanged`, `error{code,message}`, `focusState`, `exposureInfo{iso, exposureNs}`
(throttled ~4 Hz, only for UI readouts), `captureStarted`, `captureCompleted`,
`orientationChanged`.

Errors are `PlatformException(code, message)` with a closed set of codes mirrored by
a Dart `CameraErrorCode` enum, translated to user-facing text in one place
(`core/errors`). Technical details go to `Log`/`debugPrint` without image data or
file contents.

---

## 6. Project structure

Current (Phase 7). Files marked *planned* arrive in later phases.

```
android/app/src/main/kotlin/com/posecam/app/
  MainActivity.kt            registers CameraPlugin
  camera/
    CameraPlugin.kt          MethodChannel/EventChannel, runtime permission, activity lifecycle
    CameraEngine.kt          single owner of CameraDevice/session; state machine; preview;
                             AF-lock + AE-precapture still sequence; JPEG ImageReader
    CameraCapabilities.kt    CameraCharacteristics -> capability model (sent to Dart)
    CameraMath.kt            pure size selection / orientation / focal-length math (unit tested)
    OrientationTracker.kt    accelerometer rotation -> JPEG_ORIENTATION
    CameraErrors.kt          closed error-code set shared with Dart
    CameraSettings.kt        user settings + validation against capabilities (clamp / reject)
    CaptureRequestFactory.kt settings -> CaptureRequest keys (preview and still), AE strategy
  media/
    MediaSaver.kt            MediaStore Pictures/PoseCam, IS_PENDING, streamed writes, unique names,
                             free-space estimate
    GalleryPlugin.kt         `posecam/gallery`: list own photos, thumbnails, system viewer, delete
    ReferenceImageStore.kt   picked image -> upright private copy (long edge <= 2560 px), recents
    ReferencePlugin.kt       `posecam/reference`: system photo picker, list/delete/touch recents
android/app/src/test/.../CameraMathTest.kt
lib/
  main.dart                  portrait lock, theme
  core/theme/app_theme.dart  design tokens (colour, spacing, text) + component themes
  core/errors/camera_error.dart   error codes + user-facing messages
  core/navigation.dart       app-wide RouteObserver<PageRoute> (camera released while covered)
  core/preferences.dart      grid + timer (shared_preferences)
  core/utils/camera_format.dart    shutter/EV/focus/zoom formatting, ISO and shutter stops
  features/home/home_screen.dart
  features/camera/
    camera_models.dart       typed capability/open/capture/event models
    camera_service.dart      channel wrapper (throws CameraError)
    camera_state.dart        immutable CameraState + CameraStatus
    camera_controller.dart   ChangeNotifier: permission, selection, aspect, capture,
                             suspend/resume; maps native events to state
    camera_screen.dart       camera UI (top bar, preview, status overlays, shutter)
    widgets/camera_preview.dart   Texture + rotation (PreviewTransform), fitPreviewRect
    widgets/capture_button.dart
    widgets/camera_controls.dart     zoom presets, flash, PRO panel, timer/grid/resolution panel
    widgets/preview_overlays.dart    composition grid, focus indicator, countdown
    overlay/overlay_controller.dart  overlay state + resolution-independent transform math
    overlay/reference_overlay.dart   overlay drawing, gesture layer, full-screen reference
    overlay/overlay_controls.dart    visibility / opacity / lock / reset / full-screen row
  features/settings/
    settings_screen.dart            defaults, storage, privacy, permissions, About
    app_info.dart                   version/permissions of the installed build (`posecam/app`)
  shared/widgets/pill.dart          selectable pill used by camera panels and Settings
  features/gallery/
    gallery_service.dart            channel wrapper + GalleryItem
    gallery_screen.dart             PoseCam album grid, MediaThumbnail
  features/reference/
    reference_service.dart          channel wrapper + ReferenceImage model
    reference_preview_screen.dart   preview before entering the camera
test/                        Dart unit/widget tests (test/fakes: FakeCameraService, test-only)
integration_test/            on-device tests (engine API, full UI flow); run via flutter drive
test_driver/integration_test.dart   host driver: grants CAMERA over adb, then runs the test
```

`CameraManager.kt`/`CameraPreview.kt` from the brief are folded into `CameraEngine`
(Android already has a `CameraManager` class, and the preview is one session output).
`StillCapture.kt` is folded in too: the capture sequence shares the session's state machine
and threading, and splitting it would mean sharing all of that mutable state across files.

### Phase 7 implementation notes
- **Visual identity.** Black/charcoal surfaces, white primary controls, grey secondary text, one
  amber accent reserved for *active* state (focus lock, manual values, selected panel, snackbar
  action) so it never competes with the photo. All component styling lives in the theme.
- **Brand.** Adaptive vector launcher icon (lens ring, subject, amber reference outline) with a
  monochrome layer for themed icons; the same mark is drawn in Flutter on Home. Launch and
  window backgrounds are black, including the Android 12+ splash.
- **Startup.** The first frame never waits for I/O: `AppPreferences` starts with defaults and
  notifies when stored values load; the camera screen follows preference changes via a listener.
- **Camera ergonomics.** Screen kept on only while the camera is open; floating messages are
  placed over the preview (measured from the preview's position) and dismissed when a panel
  changes the layout; shutter press feedback and an animated last-photo thumbnail.

### Phase 6 implementation notes
- **RAW/DNG.** With RAW enabled (user toggle, RAW-capable cameras only) the session adds a
  RAW_SENSOR `ImageReader` at the largest RAW size; the still request targets JPEG and RAW. A
  capture completes when the JPEG, the RAW image and the still's `TotalCaptureResult` have all
  arrived; the DNG is written by `DngCreator(characteristics, result)` directly into the
  MediaStore stream with the JPEG's orientation, on an IO coroutine. A DNG failure never loses
  the JPEG. A rejected RAW session falls back to JPEG-only with a warning.
- **Storage.** Before a capture starts, free space on the shared volume is compared with a
  worst-case estimate (≈1 B/px JPEG + 2 B/px DNG + 50 MB reserve); not enough space fails fast
  with `insufficientStorage`. Write-time ENOSPC is mapped to the same error, and the pending row
  is deleted on any failure.
- **Gallery without permissions.** PoseCam lists only MediaStore rows it created (Android 10+
  allows this without READ_MEDIA_IMAGES). Thumbnails come from `loadThumbnail` (no full decode
  in Dart); viewing hands the content URI to the system viewer with a read grant. Photos from
  an earlier install are not listable; the gallery explains this and opens the system Gallery.

### Phase 5 implementation notes
- **One request builder.** `CaptureRequestFactory.apply` sets zoom, AE, AF, AWB, flash, OIS for
  both the repeating preview and the still request, so the photo uses exactly the settings the
  user composed with. Still-only additions: JPEG orientation/quality, HQ NR/edge.
- **Validation before requests.** `CameraSettings.validated(caps)` clamps numeric values to the
  camera's ranges and throws `unsupported` (with a user-facing message) for features the
  camera lacks. If applying a valid request still fails, the previous settings are restored.
- **AE strategy.** Auto; ISO-priority / shutter-priority via Android 16
  `CONTROL_AE_PRIORITY_MODE` when advertised; otherwise full manual (`AE_MODE_OFF`), where a
  single manual value freezes the other at the current auto value. The frozen value is
  reported to the UI ("1/474 fixed") rather than presented as automatic. AE-driven flash is
  refused in manual exposure; torch is allowed.
- **Focus.** Continuous AF by default; tap = `AF_MODE_AUTO` + AF/AE regions + one trigger
  (focus held until reset); long-press = tap + AE/AF lock; manual = `AF_MODE_OFF` +
  `LENS_FOCUS_DISTANCE`. Capture only takes its own AF lock in continuous mode and only cancels
  the lock it took, so a tapped point or user lock survives the shot. Tap coordinates are mapped
  to sensor space accounting for sensor orientation, the stream's aspect crop and (pre-API-30)
  the digital-zoom crop region.
- **Zoom.** `CONTROL_ZOOM_RATIO` (lets the HAL switch physical lenses) on API 30+, else
  `SCALER_CROP_REGION`. EIS is turned off where possible to keep preview framing == photo.
- **White balance.** Presets limited to `CONTROL_AWB_AVAILABLE_MODES`; Kelvin only through
  Android 16 CCT colour correction where `COLOR_CORRECTION_AVAILABLE_MODES` includes CCT. An
  RGGB-gain approximation was rejected: it is sensor-tuning dependent and would misrepresent
  colour.
- **Settings lifetime.** Kept across pause/resume, aspect/resolution changes and covered
  screens; reset when switching camera or closing the camera screen.
- **Throughput.** Dart coalesces settings updates (one in flight, later changes merged), so
  slider drags and pinch zoom never queue stale requests. Live ISO/shutter/focus/AF state are
  streamed from `CaptureResult` at 4 Hz for readouts.
- **No popups over the camera.** Pro and settings panels are in-screen; the route observer
  only counts page routes, so menus and dialogs never release the camera.
- **Not implemented:** ultra-high-resolution sensor pixel mode (`SENSOR_PIXEL_MODE_MAXIMUM_RESOLUTION`,
  e.g. full 50/200 MP on quad-Bayer sensors).

### Phase 4 implementation notes
- **Front camera is unmirrored** (product decision, 2026-12-03): the preview shows exactly what
  will be saved, so aligning with a reference in the preview gives the same alignment in the
  photo. Back camera unaffected.
- **Overlay independence.** The reference is a Flutter layer above the camera `Texture`. The
  still comes from the native Camera2 pipeline, which never sees Flutter's layers, so the
  overlay cannot be composited into a photo (verified at 100% opacity, see VERIFICATION.md).
- **Shared capture frame.** `fitPreviewRect` computes one rect from the configured aspect;
  texture, overlay and gesture layer all live in it and the overlay is clipped to it.
- **Resolution-independent transform.** Offset is a fraction of the rect, scale is relative to
  the fitted image, rotation in radians, so alignment survives aspect/camera switches.
- **Cheap opacity.** Opacity modulates the image colour (no `Opacity` save-layer); the overlay
  sits in a `RepaintBoundary` with its own listener, so slider moves don't rebuild the camera UI.
- **Gesture isolation.** The gesture layer only exists while the overlay is visible and
  unlocked. Locking it hands touches to the camera underneath (tap-to-focus in Phase 5).
- **Reference import.** Bounds-only decode → power-of-two subsample → exact scale to ≤ 2560 px
  → EXIF rotation baked in → JPEG 92 (PNG if it has alpha), on an IO coroutine. 12 most
  recent kept in app-private storage; deleting only removes PoseCam's copy.
- **Picker.** `ActivityResultContracts.PickVisualMedia().createIntent()` launched via
  `startActivityForResult`, so `MainActivity` can stay a plain `FlutterActivity`; the contract
  chooses the system photo picker, its Play-services backport, or `ACTION_OPEN_DOCUMENT`.

### Phase 3 implementation notes
- **State ownership.** `CameraController` is the single source of truth for the camera
  screen. Native `state` events drive `status`; command results (`open`, `capture`) fill in
  details. Results of superseded `open` calls (rapid switching) are ignored via a request
  counter.
- **Capture throughput.** The shutter re-enables when native returns to `previewing` (right
  after the JPEG is received), not when the save finishes; `pendingSaves` shows background
  saving.
- **Lifecycle layers.** App background / screen lock: native (Phase 2). Another route
  covering the camera screen: `RouteAware` → `suspend()`/`resume()`. Leaving the screen:
  `dispose()` → `close()`.
- **Orientation.** The UI stays portrait; control icons rotate with the physical orientation
  reported by the native `OrientationTracker`.

### Phase 2 implementation notes
- **Preview backend.** Flutter 3.44's `SurfaceProducer` uses an `ImageReader` on API 29+
  (even with Impeller disabled), so buffers arrive in raw sensor orientation and Dart rotates
  them by `SENSOR_ORIENTATION` (front: also mirrored). The SurfaceTexture branch
  (`handlesCropAndRotation == true`) is kept for safety but not reachable on our minSdk.
- **Still sizes.** Phase 2 chooses from `getOutputSizes(JPEG)` (the sizes covered by the
  guaranteed stream-combination tables). High-resolution (`getHighResolutionOutputSizes`)
  and ultra-high-resolution sensor modes are reported in capabilities and become selectable
  in Phase 5, with a session-support check.
- **Lifecycle is native-driven.** The engine remembers the requested configuration, closes on
  `onActivityPaused` / `onSurfaceCleanup` and reopens on resume / `onSurfaceAvailable`.
  Dart only observes `state` events.
- **Events** are only ever sent on the main thread (`CameraEngine.sendEvent`).

---

## 7. Milestones

| Phase | Deliverable | Exit criteria |
|---|---|---|
| 1 | Project init, config, plan | `flutter analyze`, `flutter test`, debug APK build pass |
| 2 | Native engine: discovery, open, preview texture, switch, still capture, MediaStore save + minimal debug screen | Preview visible on emulator; JPEG saved at full output size; reopen after background |
| 3 | Dart camera service, channels, state, lifecycle | Service unit tests; integration test opens/closes camera |
| 4 | Reference picker + overlay (opacity, drag, pinch, rotate, reset, lock, hide, full-screen) | Widget tests for gestures/transforms; overlay absent from saved file |
| 5 | Pro controls (zoom, focus, EV, ISO, shutter, WB, flash, timer, aspect, grid, resolution, RAW) | Each control round-trips to native and is reflected in `CaptureResult` |
| 6 | Storage hardening (errors, low storage, DNG, save confirmation, open in gallery) | Error-path tests |
| 7 | Final design system & UI polish | Visual review |
| 8 | Full test pass + real-device testing | Verification report filled with evidence |
| 9 | Release signing config, release APK, README, compatibility doc | Signed APK builds; no secrets in repo |

---

## 8. Technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| **No physical device available** | Image quality, RAW, manual sensor, flash, lens switching unverifiable | Emulator for pipeline tests; report honestly; connect a device for Phase 5/8 |
| OEMs hide physical lenses / proprietary processing (Night, HDR+, AI scene) from third-party apps | PoseCam JPEGs can look different from the stock camera | Use logical camera + zoom ratio; HQ NR/edge modes; document limitation — never claim parity without measurement |
| `SurfaceProducer` may recreate its surface (Impeller/ImageReader backend, app backgrounding) | Black preview / session error | Handle `onSurfaceAvailable`/`onSurfaceCleanup` callbacks by rebuilding the session |
| Preview vs still aspect/FOV mismatch | Overlay misaligned vs result | Same-aspect preview + contained display (decision 5) |
| Orientation math (sensor orientation × device rotation × front mirroring) | Rotated/mirrored previews or files | Portrait-locked camera UI with rotating icons; centralized orientation helper with unit tests |
| Manual AE ↔ auto transitions on LIMITED devices | Invalid requests, session errors | Capability gating + validated settings + restore-on-failure |
| AGP 9 is new; plugin compatibility (`shared_preferences`) | Build breaks | Only one pub plugin with native code; verified in Phase 1/3 builds |
| Large reference images (50 MP+) | OOM | Native `inSampleSize` decode to ≤ 2560 px long edge with EXIF rotation, off main thread |
| High-res JPEG (e.g. 50–200 MP) memory | ImageReader buffer pressure | `maxImages = 2`, bytes streamed straight to MediaStore, image closed immediately |

---

## 9. Testing strategy

1. **Dart unit tests** — capability parsing, settings validation, shutter-speed
   formatting (`1/250 s`), overlay transform math, error mapping, controller state
   transitions against a test double of the service (test-only; never shipped).
2. **Widget tests** — overlay gestures (drag/pinch/rotate/lock), controls hidden
   when capability absent, capture button states.
3. **Kotlin JVM unit tests** — pure logic extracted from Camera2 types: output size
   selection, preview-size matching, tap→sensor coordinate mapping, JPEG
   orientation, exposure value validation, filename generation.
4. **Integration tests** (`integration_test/`, run on emulator/device) — launch →
   permission → open camera → capture → assert MediaStore row exists with the
   expected width/height → background/foreground → camera reopens.
5. **Image verification script** — `adb pull` saved files and report
   dimensions, size, EXIF orientation/make/model/exposure, compared with the
   selected output size and preview size.
6. **Manual real-device checklist** — every row of the brief's §14 list, recorded in
   `docs/VERIFICATION.md` as *tested / implemented-not-tested / unsupported /
   not implemented*.
7. **Permission check** — release permissions listed with `aapt2 dump permissions` and
   compared with the README; the app works fully in airplane mode (ads simply don't show).

---

## 10. Permissions

| Permission | Why |
|---|---|
| `android.permission.CAMERA` | Required to open the camera. Requested at runtime when entering the camera screen. |

That is the only runtime permission. No storage permission: MediaStore
inserts of the app's own files and the system photo picker (which grants access only to the
selected image) need none on API 29+.
Install-time permissions added by libraries: `INTERNET`, `ACCESS_NETWORK_STATE`, `AD_ID` and
the ad-services permissions (Google Mobile Ads, Phase 12); `WAKE_LOCK` and `FOREGROUND_SERVICE`
(WorkManager, used by ML Kit).

---

## Pose match (Phase 11)

- **Detection:** ML Kit pose detection (base model, bundled in the APK, runs on the device; no
  download, no network). Reference: `PosePlugin` (`posecam/pose`, single-image mode) on the
  stored upright reference copy, cached per path. Live: `LivePoseAnalyzer` on a small
  YUV_420_888 stream (same aspect as the preview, long edge at most 640) added to the session
  only when pose match is on and a reference is loaded. Frames are copied to NV21 and released
  at once; one detection at a time, at most ~15/s; rotation = sensor orientation, so landmarks
  are in the upright, unmirrored preview space (the same space the overlay is drawn in).
- **Session fallback:** if the camera rejects the extra stream, the session is retried without
  it first (warning `poseUnavailable`), before the RAW and resolution fallbacks.
- **On/off:** `setPoseDetection` runs detection only while Flutter has a reference pose; results
  arriving after "off" are dropped on the main thread.
- **Matching (Dart, `PoseMatcher`):** the reference pose is placed with the overlay's transform
  (fit, scale, rotation, offset). Score = 60% limb directions (12 bones, linear to 0 at 90°) +
  40% placement of 13 body points (linear to 0 at 0.8 torso lengths). Limbs the reference shows
  but the camera can't see count as 0. Hints: closer / step back / left / right / up / down.
  The score and live landmarks are smoothed.
- **Display:** badge and skeleton are Flutter layers over the preview, independent of overlay
  opacity/visibility, and never part of the capture pipeline.
- **Release build notes:** `proguard-rules.pro`
  keeps ML Kit's reflectively loaded classes and WorkManager's Room database (both broke under
  R8 and were found on the emulator and phone).

---

## Free version, Pro and ads (Phase 12)

- **`Entitlements`** (`lib/features/monetization/entitlements.dart`, ChangeNotifier,
  SharedPreferences): `isPro`; 3 pose-match sessions per calendar day (a session = one camera
  visit where pose match starts, counted once the reference pose is found); a rewarded ad
  unlocks pose match for 1 hour; free shows the 5 most recent references. Pro (bought in
  Phase 13; "Simulate Pro" switch in debug builds) removes all limits and ads.
- **`AdService`** (`ad_service.dart`): `GoogleAdService` runs the UMP consent flow
  (`requestConsentInfoUpdate` → `loadAndShowConsentFormIfRequired`), starts `MobileAds` only if
  `canRequestAds()`, and preloads one interstitial and one rewarded ad. Banners are large
  anchored adaptive banners sized to the screen width. `InterstitialPacer`: a full-screen ad
  only when leaving the camera after taking a photo, at most once per 3 minutes. `NoAdService`
  for Pro and tests. Unit IDs from `--dart-define`, sample IDs by default and always in debug.
- **`Monetization`** (`monetization.dart`): InheritedWidget above `MaterialApp`. Without it
  (widget tests) everything is unlocked and there are no ads. `of()` hands Pro users a
  `NoAdService`, so they never trigger an ad request.
- **Placements:** banner as `bottomNavigationBar` of Home and Gallery. Nothing on the camera
  screen except the rewarded video the user starts from the locked pose badge. Manual
  ISO/shutter/focus tabs and RAW show a lock and the Pro sheet on the free version; a stored
  RAW preference is ignored while free.

## PoseCam Pro subscription (Phase 13)

- **`BillingService`** (`lib/features/monetization/billing_service.dart`):
  `GooglePlayBillingService` on the `in_app_purchase` plugin (Play Billing Library 9).
  `start()` listens to the purchase stream, then `restore()`: `queryPastPurchases` → an active
  `posecam_pro` purchase in state *purchased* sets `Entitlements.purchasedPro`, none clears it,
  an error changes nothing. Re-checked on app resume (at most every 10 minutes). Unacknowledged
  purchases are completed (acknowledged) in both paths.
- **Plans:** `queryProductDetails({'posecam_pro'})` returns one entry per eligible offer;
  `plansFromOffers` keeps one per base plan (lowest first payment), labels the recurring price
  and period from the last pricing phase, the trial/intro from the first, and the saving per
  month against the dearest plan. Sorted shortest period first; the sheet shows the longest as
  the main button.
- **Buying:** `buyNonConsumable` with the offer's product details; the `Future` completes on the
  next stream update for the product (purchased / pending / cancelled / error). Pending payments
  turn Pro on later, when the stream reports *purchased*.
- **`Entitlements`:** `isPro = purchasedPro || simulatedPro`; `simulatedPro` is the debug-only
  developer switch, persisted separately and ignored in release builds, so a Play check never
  undoes it and it never leaks into release.
- **Ads after expiry:** `main.dart` starts the ad SDK whenever entitlements change to free
  (e.g. a subscription ended), not only at launch.
- `NoBillingService` (no scope / tests) and `FakeBillingService` (tests).
