# PoseCam — Feature Verification Log

Every row records a test that was actually executed, with its evidence. Status values:
**Tested** (implemented and verified), **Implemented, not tested**, **Unsupported on tested
hardware**, **Not implemented**.

## Test devices

| Device | Android | Notes |
|---|---|---|
| Emulator `Pixel_8_Pro` (x86_64, 16 KB pages) | API 37 | Camera 10 = back "virtual scene" (LIMITED, 1280×960 max JPEG, RAW yes, manual sensor no). Camera 1 = front emulated (FULL, 1920×1440 max JPEG, manual sensor yes, RAW yes). Software HAL: **not representative of image quality.** |
| Samsung Galaxy S23 FE (SM-S711B, Exynos 2200) | 16 (API 36), One UI build S711BXXSJGZI6 | Public cameras: 0 = back logical (FULL, zoom 0.55–8×, switches main/ultra-wide/tele), 1 = front 10 MP (LIMITED), 2 = ultra-wide 12 MP (LIMITED), 3 = front variant. Main JPEG max 4080×3060 (50 MP GN3, 4-in-1 binned); RAW 4080×3060; manual sensor on all; flash on back; **no** AE priority modes, **no** Kelvin (CCT) range, **no** ULTRA_HIGH_RESOLUTION capability. |

---

## Phase 2 — native Camera2 engine (2026-12-02, emulator)

| Feature | Status | Evidence |
|---|---|---|
| Camera enumeration + capabilities | Tested | Integration test `enumerates cameras with real capabilities`; engine screen lists `1 · front · 27mm`, `10 · back · 14mm` with hardware level, max JPEG, manual/RAW flags from `CameraCharacteristics`. |
| Camera open + live preview (Flutter `Texture` via `SurfaceProducer`) | Tested | Screenshots of back + front preview; `dumpsys media.camera` shows PoseCam as the active client. Backend reported: ImageReader (Impeller). |
| Preview orientation (portrait UI) | Tested | Back (sensor 90°) and front (sensor 270°) previews upright. |
| Front-camera preview mirroring | Tested | Preview is the horizontal mirror of the saved photo (side-by-side comparison). Saved photo is not mirrored. |
| Camera switching | Tested | Back → front → back via engine screen; log shows `Camera closed: reopening` then `Opening camera …`; no duplicate sessions. |
| Still capture through Camera2 (`TEMPLATE_STILL_CAPTURE` → JPEG `ImageReader`) | Tested | Integration test captures on every camera; logs `JPEG received 1280x960 … 1313 ms after shutter press`. Not a preview frame: separate BLOB stream configured (`configureStreams` stream 1 format=BLOB). |
| Capture resolution = selected output size | Tested | Back 4:3 → 1280×960, back 16:9 → 1280×720, front 4:3 → 1920×1440; MediaStore `width/height` and pulled file match exactly. Integration test asserts still size = largest JPEG size of the aspect. |
| Preview aspect = still aspect (WYSIWYG framing) | Tested | Integration test asserts preview/still aspect match for 4:3, 16:9, 1:1; captured photo framing matches preview screenshot. |
| JPEG quality / no recompression | Tested | Pulled file's luma quantization table is all 1s (quality 100); bytes written unmodified from HAL. |
| EXIF preserved | Tested | Pulled file: Make=Google, Model=sdk_gphone16k_x86_64, ISO 200, 1/100 s, f/4, DateTimeOriginal present. |
| Orientation | Tested | Back: `JPEG_ORIENTATION` 90 → EXIF 6; front: 270 → EXIF 8. EXIF-transposed image is upright (960×1280). |
| MediaStore save (Pictures/PoseCam, IS_PENDING, unique names) | Tested | `content query` shows `PoseCam_20261202_232538.jpg … relative_path=Pictures/PoseCam/ is_pending=0`; integration test checks name pattern and `content://media/` URI. |
| Save timing | Measured | Byte write 9–59 ms; MediaProvider insert ≈1 s + publish 0.4–1.7 s on the emulator. Runs on IO dispatcher; preview resumes before saving finishes. |
| Release on background / screen lock / back navigation | Tested | `dumpsys media.camera` active clients become `[]` after HOME, KEYCODE_SLEEP and BACK; logs `Camera closed: app paused` / `closed by app`. |
| Reopen on return | Tested | Same camera + aspect reopened after HOME and after unlock; capture after resume saved correctly. |
| Concurrent capture request | Tested | Integration test: second `capture()` while one is in flight is rejected with an error; first completes. |
| Capture after close | Tested | Integration test: `capture()` after `close()` throws, no crash. |
| Permission: denied → retry → permanently denied → settings | Tested | Denied once → "Grant access"; denied again → "Open settings"; tapping it launched `com.android.settings/.applications.InstalledAppDetails`. |
| Camera in use by another app | Implemented, not tested | Error mapping exists (`CAMERA_IN_USE`, `DISCONNECTED`); not reproducible on the emulator. |
| SurfaceTexture preview backend (`handlesCropAndRotation = true`) | Unsupported on tested hardware | Flutter 3.44 uses the ImageReader backend on API 29+ even with Impeller disabled; branch covered by unit tests only. |
| High-resolution (non-burst) / max-resolution sensor modes | Not implemented | Phase 5 resolution selection. Phase 2 uses `getOutputSizes(JPEG)` (guaranteed stream combinations). |
| Image quality vs. stock camera | Not tested | Requires a physical device. |

### Bugs found and fixed during Phase 2 testing
1. **Crash on capture**: the `captureStarted` event was sent to Flutter from the camera thread
   (`Methods marked with @UiThread must be executed on the main thread`). Fixed by routing every
   engine event through one `sendEvent()` that always posts to the main thread.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 7/7 passed
- Kotlin JVM unit tests (`CameraMathTest`): 10/10 passed
- `flutter test integration_test/camera_engine_test.dart -d emulator-5554`: 5/5 passed

---

## Phase 3 — Flutter camera service, state and lifecycle (2026-12-03, emulator)

| Feature | Status | Evidence |
|---|---|---|
| Camera screen opens real camera from Home | Tested | `app_flow_test` (integration): Home → "Open camera" → preview `Texture` → capture enabled; screenshot shows lens label `Back · 14mm`, aspect `4:3`, output `1280 × 960`. |
| Capture through UI with saved confirmation | Tested | `app_flow_test`: snackbar `Saved to Pictures/PoseCam · W×H` with dimensions equal to the configured output; manual capture logged `Saved PoseCam_20261203_001456.jpg`. |
| Capture available again before save completes | Tested | Controller unit test `is ready again before saving completes`; two quick captures both save (`pendingSaves` 2 → 0). |
| Camera switching from UI | Tested | `app_flow_test` (lens label changes); widget test (front camera opened). Switch button hidden when only one facing exists (widget test). |
| Aspect change from UI | Tested | `app_flow_test` (`16:9` shown, camera reopened); widget test (output `4080 × 2296` with fake). |
| Superseded opens (rapid switching) don't surface errors | Tested | Controller unit test. |
| Camera released when another route covers the screen; reopened on return | Tested | `app_flow_test`: native capture rejected (camera closed) while covered; capture enabled after pop. Widget test asserts `close`/`open` calls. |
| Camera released when leaving the screen | Tested | `app_flow_test`: native capture rejected after Back; widget test. |
| Native background/foreground transitions reflected in UI state | Tested | Controller unit tests with native event sequences (closed → opening → previewing); device behaviour verified in Phase 2. |
| Errors shown with understandable text + Retry | Tested | Widget test (`cameraInUse` → message → Retry → preview); controller test for native `disconnected` event. |
| Permission denied / permanently denied UI | Tested | Widget tests (Grant access → retry; Open settings → `openAppSettings`); device flow verified in Phase 2. Permission re-checked when returning from settings (app lifecycle `resumed`). |
| Icons stay upright when the phone is rotated (portrait-locked UI) | Tested | Emulator rotated 90°: native log `device rotation 0 -> 90`, Dart received `CameraOrientationEvent`, screenshot shows top-bar text rotated with glyph tops toward world-up. |
| Landscape photo orientation | Tested | Capture while rotated: EXIF 3; EXIF-applied image is upright 1280×960. |
| Capture feedback (shutter blink, haptic) | Implemented, not tested | Blink visible in the UI; haptics cannot be observed on the emulator. |

### Problems found during Phase 3 testing
1. **Integration tests lost the CAMERA grant**: `flutter test integration_test` reinstalls and
   uninstalls the app per file, so a grant made beforehand never survives. Fixed by running
   them with `flutter drive` and a host driver (`test_driver/integration_test.dart`) that
   grants the permission over adb; the tests wait for the grant (`integration_test/support.dart`).
2. **Emulator System UI ANRs** under heavy load (guest load average ~12 on 4 vCPUs during test
   runs). Emulator-side; PoseCam kept running.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 36/36 passed (models, controller, camera screen widgets, home)
- Kotlin JVM unit tests: 10/10 passed
- `flutter drive … camera_engine_test.dart`: passed; `flutter drive … app_flow_test.dart`: passed (emulator-5554)

---

## Phase 4 — Reference overlay engine (2026-12-03, emulator)

| Feature | Status | Evidence |
|---|---|---|
| System photo picker (no storage permission) | Tested | "Select reference photo" opened `com.google.android.photopicker` ("PoseCam will only have access to the photos you select"); selection returned to the app. |
| Large image handling + EXIF orientation | Tested | 8160×6120 (50 MP) JPEG with EXIF 6 → log `Imported reference 8160x6120 (exif 6) -> 1920x2560`; preview screen shows it upright. Kotlin tests for subsample/target size (incl. 200 MP). |
| JPEG/PNG references | Tested (JPEG on device; PNG in widget/integration tests) | 1200×1600 JPEG imported unchanged; PNG files used by widget and integration tests. PNGs with transparency are stored as PNG to keep alpha. |
| Preview before entering the camera | Tested | Reference preview screen with dimensions and "Use as reference"; backing out does not open the camera (widget test). |
| Recent references (local only) | Tested | Recents strip on Home after import (screenshot); tap reuses; long-press → confirm → removed (widget test). Max 12, stored in app-private storage. |
| Overlay displayed over live preview, clipped to capture frame | Tested | Screenshot over the native preview; integration test asserts the overlay rect lies within the preview rect. |
| Default opacity ≈45%, 0–100% slider | Tested | Screenshot shows 45%; slider dragged to 100% on device; widget test. |
| Drag to move | Tested | Real touch swipe on the emulator moved the overlay; widget + integration tests. |
| Pinch to resize | Tested (widget test) | Two-pointer gesture test: width > 1.5×. Not testable with adb single-touch input. |
| Two-finger rotation | Tested (unit test) | Controller math test (cumulative rotation). Multi-touch twist not reproducible on the emulator via adb. |
| Reset position / size / rotation / all | Tested | Unit tests for each; widget test for "Reset all" through the menu. |
| Hide / show, lock / unlock | Tested | Widget tests (hidden overlay removed; locked overlay ignores drags and gesture layer is removed). |
| Full-screen reference mode | Tested | Widget test opens/closes; reference shown at full opacity, pinch-zoomable. |
| Overlay keeps relative position across aspect changes | Tested | Widget test (relative x within 1%). |
| **Overlay never in the saved photo** | **Tested** | Overlay at **100%** opacity covering ~80% of the frame with a magenta silhouette: on-screen control region 11.19% magenta / 62.02% pure white; saved `PoseCam_20261203_004609.jpg` **0.000% magenta / 0.00% pure white** (scene only). |
| Front camera unmirrored (preview == photo) | Tested | Front preview vs saved front photo: mean abs pixel difference 10.5, vs 56.2 against the mirrored photo. |
| Overlay does not trigger camera focus | Implemented, not tested | Gesture layer only exists while the overlay is unlocked; tap-to-focus arrives in Phase 5 and will be tested against it. |

### Problems found during Phase 4 testing
- None in the app. Two test-procedure corrections: this photo picker build needs **Done** after
  selecting in single-select mode, and my first adb taps on the overlay controls hit ~85 px
  above the row (misread from a scaled screenshot); re-measured from a full-resolution crop.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 65/65 passed (adds overlay controller, overlay widget, home/reference flow tests)
- Kotlin JVM unit tests: 12/12 passed (adds ReferenceImageStoreTest)
- `flutter drive … app_flow_test.dart` (now includes overlay over live preview + capture): passed;
  `flutter drive … camera_engine_test.dart`: passed (emulator-5554)

---

## Phase 5 — Professional camera controls (2026-12-03, emulator)

Emulator camera capabilities used for testing (from `dumpsys media.camera`):
camera **1** (front, FULL): zoom 1–12.93×, flash, all AWB presets, AF incl. manual (min focus
10.2 D), AE flash modes, EV −24…24, ISO 100–1000, exposure 13.6 µs–10.3 s, AF+AE regions,
**CCT white balance 2000–10000 K**, no AE priority modes. Camera **10** (back, LIMITED): no zoom,
no flash, AWB auto only, single-shot AF + AF region, EV −6…6, no manual sensor.

Verified through what the camera reports (`CaptureResult` values streamed as exposure events,
applied settings returned by the engine, and the saved JPEGs), not through the request alone.

| Feature | Status | Evidence |
|---|---|---|
| Capability-gated UI | Tested | Back camera: no flash button, no zoom presets, PRO shows only supported tabs; front camera: flash, 1×–10× presets, EV/ISO/Shutter/Focus/WB tabs (screenshots). Widget tests for gating (front fake → "no manual controls"). |
| Manual ISO + shutter | Tested | Device test: live CaptureResult ISO 400 / 1/60; saved `PoseCam_20261203_011830.jpg` EXIF **ISO 400, ExposureTime 0.0167 s**. |
| Manual ISO only (no ISO-priority AE) | Tested | Engine freezes shutter at the current auto value and reports it; UI shows "1/474 fixed" with live readout ISO 400 · 1/474 (screenshot); device test checks `derivedExposureNs` ≈ prior auto value and return to auto clears it. |
| ISO/shutter priority AE (Android 16) | Implemented, not tested | Used when `CONTROL_AE_AVAILABLE_PRIORITY_MODES` advertises it; the emulator reports only OFF. |
| Exposure compensation | Tested | Device test: applied and clamped to range; disabled in UI during manual exposure. |
| Manual focus | Tested | Device test: live `LENS_FOCUS_DISTANCE` matches requested diopters (±0.05). |
| Tap to focus / meter | Tested | Device test: AF_MODE_AUTO + region at point, CaptureResult AF state FOCUSED/NOT_FOCUSED_LOCKED; capture keeps tapped focus. Widget test: tap maps to normalized point (0.25, 0.75). Kotlin tests for point→sensor mapping (all orientations, aspect crop, clamping). |
| AE/AF lock (long-press or chip) | Tested (widget + controller) | Lock sets `CONTROL_AE_LOCK` and AF trigger; UI shows AE/AF LOCK. Device-level lock behaviour not separately measured. |
| Zoom (ratio, presets, pinch) | Tested | Device test: 2.0× applied, 1000× clamped to 12.93×; max-zoom photo differs strongly from 1× photo (mean diff 81) and matches a center crop of it. Widget tests: presets from range, pinch zoom without overlay, pinch goes to overlay when unlocked. |
| White balance presets | Tested | Device test: daylight preset applied; UI offers only supported presets (widget test). |
| Manual Kelvin (CCT) | Implemented, **not verified** | Request applied and clamped on the emulator (device test) and the 2500 K / 9000 K photos differ, but only by 2.6% in R/B and in the opposite direction to the physical convention. The emulator HAL's colour pipeline is not representative; needs a real Android 16 device with CCT support. |
| Flash (off/auto/on/torch) | Tested (logic) | Device test: torch allowed with manual exposure; AE flash refused with an explanatory `unsupported` error; cycle shows only modes the camera's AE supports (widget test). Real flash firing not observable on the emulator. |
| Timer (3 s / 10 s) | Tested | Controller (fakeAsync) and widget tests: countdown shown, capture after countdown, shutter press cancels. |
| Grid (thirds, crosshair, center grid, golden) | Tested | Screenshot with rule-of-thirds lines; widget test; persisted with shared_preferences. |
| Capture resolution selection | Tested | Device test: explicit smaller size produces exactly that JPEG size; invalid size rejected (`invalidArgument`). Widget test lists high-res sizes (HR) from capabilities. |
| High-res size fallback | Implemented, not tested | If a high-res size is rejected at session configuration, the engine retries with the largest standard size and warns the user. Emulator has no high-res sizes. |
| Settings persistence rules | Tested | Device test: kept across aspect change and covered screen; reset for another camera and after closing the camera screen. |
| Unsupported controls rejected, never faked | Tested | Device test on the LIMITED camera: manual ISO, Kelvin and flash requests rejected with `unsupported`; camera keeps working. |

### Bugs found and fixed during Phase 5
1. **Popup menus released the camera** (Phase 4 regression): the overlay's Reset menu is a
   popup route, and the camera screen closed the camera for *any* covering route. The route
   observer now only reports page routes. Regression test verified to fail on the old code.
2. **Settings leaked into a new camera session**: closing the camera screen kept manual
   settings for the next visit. Closing now resets them; a covering screen keeps them.
3. **Stop lists opened scrolled to the start**, hiding the current ISO/shutter; they now scroll
   the selected (or live) value into view.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 99/99 passed
- Kotlin JVM unit tests: 28/28 passed (CameraMath 16, CameraSettings 10, ReferenceImageStore 2)
- `flutter drive`: `pro_controls_device_test` 12/12, `camera_engine_test` passed, `app_flow_test` passed (emulator-5554)

---

## Phase 6 — Gallery, storage and RAW/DNG (2026-12-03, emulator)

| Feature | Status | Evidence |
|---|---|---|
| RAW + JPEG capture (optional, RAW-capable cameras only) | Tested | Device test: `PoseCam_20261203_014225.jpg` + `.dng` share a name; DNG 1920×1440 = RAW stream size; log `Capture complete 1920x1440 + RAW 1920x1440`, DNG written in 310 ms. |
| DNG validity | Tested | Pulled DNG parsed on host: TIFF `II*`, DNGVersion 1.4, 16-bit CFA (Photometric 32803, RGGB), 1920×1440, BlackLevel 64 / WhiteLevel 1023, ColorMatrix1, Make/Model; **Orientation 8 = the JPEG's EXIF orientation**. |
| RAW fallback | Implemented, not tested | If a session with RAW is rejected, retry JPEG-only and warn. Emulator accepted RAW on all tested configurations. |
| RAW toggle hidden where unsupported | Tested | Widget test (camera without RAW shows no toggle); preference remembered. |
| DNG failure keeps the JPEG | Tested (widget) | JPEG result returned with `rawError`; user told the DNG was not saved. |
| Saved-photo confirmation with View | Tested | Snackbar "Saved to Pictures/PoseCam · W×H [+ DNG]" with View → system viewer (widget test); last-photo thumbnail in the camera opens the photo (widget test). |
| PoseCam album (MediaStore) | Tested | Device test: list contains new JPEG + DNG with correct MIME (`image/x-adobe-dng`), dimensions and size; newest first. |
| Thumbnails | Tested | Device test: `ContentResolver.loadThumbnail` returns JPEG bytes (FF D8). |
| Delete (own photos, with confirmation) | Tested | Device test: delete removes the row from MediaStore; widget test: nothing deleted without confirmation. |
| Photos from earlier installs | Limitation, handled | Without a media permission Android only lists photos created by the current install (seen on the emulator after test reinstalls). The gallery says so and offers "Open Gallery app" instead of requesting broad photo access. |
| Unique filenames | Tested | Kotlin test (`_1`, `_2` within a second); device test: 3 rapid captures → 3 distinct names. |
| Insufficient storage | Tested | Emulator filled to 31 MB free: engine refused before capturing ("31 MB free, about 53 MB needed"), app received `insufficientStorage`; filler removed afterwards. Write-time ENOSPC still mapped to the same error. |
| JPEG/EXIF untouched | Tested (Phase 2/5) | Unchanged path: HAL bytes written as-is. |

### Notes
- On the first low-storage attempt the shutter tap did not register (no log at all); the repeat
  attempt produced the result above.
- Device-level test runs reinstall the app, which is why older photos disappear from PoseCam's own
  list on the test emulator (see limitation above).

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 108/108 passed
- Kotlin JVM unit tests: 32/32 passed (adds MediaSaverTest)
- `flutter drive`: `storage_device_test` 5/5, `pro_controls_device_test` 12/12, `camera_engine_test`, `app_flow_test` passed (emulator-5554)

---

## Phase 7 — Design system and UI polish (2026-12-03, emulator)

| Item | Status | Evidence |
|---|---|---|
| Design system (tokens, typography, component themes) | Done | `core/theme/app_theme.dart`: colour/spacing/text tokens; button, slider, switch, dialog, menu, snackbar, list and page-transition themes. Screens no longer hard-code component styles. |
| Adaptive launcher icon (+ themed monochrome) | Tested | APK badging lists `mipmap-anydpi-v26/ic_launcher.xml` for all densities; icon rendered and checked at 48 px; default Flutter PNGs removed. |
| Dark splash (no white flash) | Tested | Android 12+ system splash shows the black background with the PoseCam mark (screenshot). |
| Home redesign | Tested | Screenshot: mark, Photos and Settings actions, three-step explainer, recents, primary/secondary actions. Widget test: no overflow on a 360×640 dp phone with recents (scrolls). |
| Settings & About | Tested | Grid, timer, RAW, starting overlay opacity, clear recents (confirmed), storage location, privacy statement, permissions read from the installed package, version, licenses. Release build shows **only "Camera (to take photos)"** and Version 1.0.0 (1) (screenshot). Preferences persist across an app restart (release, screenshot). |
| Keep screen on while composing | Tested | `dumpsys window`: `KEEP_SCREEN_ON` set while the camera is open, not on Home. |
| Capture feedback | Tested | Shutter press scale + blink + haptic; saved message with View floats over the preview, clear of the overlay controls and shutter (widget test + screenshot); thumbnail animates in. |
| Overlay starts at the user's default opacity | Tested | Widget test (70% default → camera shows 70%). |
| Faster first frame | Measured | `main()` no longer waits for preferences; release "Displayed" 4.3 s / 2.5 s after the change vs 4.8 s / 12.6 s before on the same emulator. The emulator's timing is noisy; real-device startup has not been measured. |

### Problems found and fixed during Phase 7
1. **Home overflowed on short screens** when recent references were shown (73 px); it now
   scrolls with the actions pinned to the bottom when there is room.
2. **Saved message covered the overlay controls** for 3 s after every shot; messages are now
   positioned over the bottom of the preview, and dismissed when a panel opens (the panel
   would otherwise slide under it). Both covered by regression tests that fail on the old code.
3. **First frame waited for SharedPreferences** (a JNI-backed plugin); preferences now load in
   the background and update the UI when ready.
4. **Android 17 implied permission**: debug builds report `ACCESS_LOCAL_NETWORK` (implied by
   the debug-only INTERNET permission); Settings labels it as such. Not present in release.
5. **`getPackageInfo(PackageInfoFlags)` needs API 33** while minSdk is 29; guarded with the
   legacy call on older versions.
6. **Saved message failed to appear outside the app theme** (found by the on-device app-flow
   test): the new positioned message set a margin but relied on the theme for floating
   behaviour, so `showSnackBar` threw in a theme-less host. Floating is now set explicitly;
   a widget test without the theme reproduces the original assertion and passes with the fix.

### Not reproduced
- Once during manual testing the overlay was found hidden at 0% opacity after a capture, while
  the emulator's virtual scene had also moved by itself (stray input to the emulator window). A
  repeat showed capture does not change overlay state; both values only change from explicit
  input on their controls.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 120/120 passed (adds settings/About, small-screen, message placement tests)
- Kotlin JVM unit tests: 32/32 passed
- `flutter drive` (emulator-5554): `app_flow_test` passed (after fix 6); `camera_engine_test` 7/7,
  `storage_device_test` 5/5 and `pro_controls_device_test` 12/12 passed on the same build before
  the one-line snackbar fix

---

## Phase 8 — Real-device testing (2026-12-03, Galaxy S23 FE)

| Item | Status | Evidence |
|---|---|---|
| Camera engine on real Camera2 HAL | Tested | `camera_engine_test` 5/5 on the S23 FE: every public camera opens, previews and captures a full-size still; aspect sizes match; double capture rejected; close emits closed. |
| Full-resolution stills | Tested | Pulled JPEGs: main 4080×3060, front 3648×2736, ultra-wide 4000×3000, matching each camera's largest public JPEG size. EXIF make/model `samsung SM-S711B`, focal length per lens (5.54 / 3.21 / 1.74 / 7.12 mm). |
| Manual ISO + shutter reach the photo | Tested | `pro_controls_device_test`: ISO 200, 1/60 s requested → CaptureResult and EXIF both ISO 200, 0.01667 s. |
| Focus, exposure compensation, zoom, flash/torch, settings persistence | Tested | `pro_controls_device_test` 11/11. At 8× the logical camera switched to the 7.12 mm telephoto by itself (EXIF). |
| Unsupported controls hidden, never faked | Tested | Kelvin and ISO/shutter priority are absent on this phone; the device test's unsupported-control checks pass and the UI does not offer them. |
| RAW (DNG) | Tested | `storage_device_test`: DNG at the full 4080×3060 RAW size saved next to the JPEG (TIFF `II*` header, 25 MB). |
| Storage, gallery, delete, unique names | Tested | `storage_device_test` 5/5; `app_flow_test` 2/2 (overlay over live preview, capture still works). |
| Overlay absent from photos | Tested | Overlay-test capture inspected: no reference image in the saved JPEG. |
| Cold start (release) | Measured | `am start -W`, 5 runs after force-stop: 473, 306, 302, 324, 287 ms TotalTime. |
| Shutter → JPEG latency | Measured | 0.39–1.67 s, including AF lock + AE precapture (0.99 s for the hand-held real-scene shot); MediaStore save 81–225 ms after the JPEG arrives. Slower than Samsung's own app; a candidate for later tuning (e.g. skipping precapture when AE is converged). |
| Image quality (real scene) | Checked | Hand-held indoor shot, ISO 518, 1/33 s, f/1.8: correct exposure and natural colour; slightly soft at 100%, consistent with hand-held 1/33 s. One scene only. |
| Release permissions | Tested | `dumpsys package`: only `android.permission.CAMERA`. |
| Uninstall keeps photos | Tested | Uninstalled PoseCam with three of its photos in Pictures/PoseCam; all three remained. |
| 50 MP mode for apps | **Unsupported on tested hardware** | See below. |
| Flash firing in a dark scene, every zoom stop by hand, real pose session | **Not tested by hand** | Covered only by the automated torch/flash-mode and zoom tests. |

### 50 MP experiment (S23 FE)
The GN3 sensor's 8160×6120 mode appears only in Samsung's private
`samsung.android.scaler.availablePictureStreamConfigurations` tag. A temporary probe (removed
after the test) asked camera 0 for 8160×6120 directly:
- JPEG, default pixel mode: session **configured**, buffer 8160×6120, but the JPEG inside is
  **1920×1440** (2.8 MP, per its own header). Not a real 50 MP image.
- JPEG or RAW with `SENSOR_PIXEL_MODE_MAXIMUM_RESOLUTION`: refused ("sensor pixel modes … are not valid").
- RAW, default mode: refused ("no supported stream configurations").
- `getHighResolutionOutputSizes`, the maximum-resolution stream map and `ULTRA_HIGH_RESOLUTION_SENSOR`: all empty or absent.

Conclusion: 12.5 MP (binned, full field of view) is the real maximum for third-party apps on
this phone. PoseCam doesn't offer a "50 MP" option here. On phones that publish
high-resolution sizes, they appear automatically as "HR".

### Problems found and fixed during Phase 8
1. **A capture size chosen on one camera carried over to another**: picking 960×720 on the
   front camera and switching back made the main camera shoot 0.7 MP with no option
   highlighted (seen on the S23 FE). Capture size now resets to each camera's largest when
   switching; verified on the phone (1.6 MP → front → back reopened at 4080×3060).
2. **Selected option hidden off-screen** in the Grid/Resolution rows: rows now scroll the
   current choice into view (screenshot on the phone).
3. **Largest size unlabelled**: the top resolution reads "· Max" with a note that it is the
   largest photo the camera offers to apps.
All three are covered by widget tests that fail on the previous code.

### Investigated, not a PoseCam problem
- Camera errors 3–5 (request/result/buffer) in logcat during camera close are the framework
  reporting in-flight frames aborted by `close()`; no `ERROR_CAMERA_DEVICE`, no failed test.
- Photos missing from Pictures/PoseCam were found in Samsung Gallery's Recycle Bin
  (`Android/.Trash/com.sec.android.gallery3d`): deleted through Gallery, not by PoseCam.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 123/123 passed
- Kotlin JVM unit tests: 32/32 passed
- `flutter drive` on the S23 FE: `camera_engine_test` 5/5, `storage_device_test` 5/5,
  `pro_controls_device_test` 11/11, `app_flow_test` 2/2 (test counts exclude setUpAll/tearDownAll)

---

## Phase 9 — Release build and signing (2026-12-03, Galaxy S23 FE)

| Item | Status | Evidence |
|---|---|---|
| Release signing from `key.properties` or environment | Tested | Built with a throwaway test keystore (outside the repo, via `POSECAM_*` variables); `apksigner verify`: v2 signature valid, signer `CN=PoseCam TEST ONLY - do not distribute`. The `.aab` is signed by the same certificate (`keytool -printcert -jarfile`). |
| Missing key refused when required | Tested | `POSECAM_REQUIRE_RELEASE_KEY=true` with no key → build fails: "a release key is required … but none is configured". |
| Incomplete key settings refused | Tested | Only `POSECAM_STORE_FILE` set → build fails: "release signing is incomplete; missing: storePassword, keyAlias, keyPassword". |
| No secrets in the repository | Tested | `git check-ignore`: `android/key.properties` ignored; `*.jks`/`*.keystore` ignored; only `android/key.properties.example` (placeholders) is committed. |
| Split APKs per CPU type | Tested | `--split-per-abi`: arm64-v8a 17.2 MB, armeabi-v7a 14.7 MB, x86_64 18.6 MB (vs 48.0 MB fat APK); version codes 2001/1001/4001. |
| App Bundle | Built | `app-release.aab` 46.9 MB, signed. Not uploaded to Play. |
| Code shrinking | Tested | R8 ran (`mapping.txt` produced); shrunk release APK captures correctly on the S23 FE. |
| Release manifest | Tested | `aapt2`: not debuggable, `allowBackup=false`, targetSdk 36. Runtime permission: only `CAMERA`. Also present: `com.posecam.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` (signature-level, added by AndroidX, not user-visible). |
| Signed APK on a real phone | Tested | arm64 APK installed on the S23 FE: cold start 911 / 388 / 443 ms; main-camera capture 4080×3060 saved (1.19 s shutter→JPEG), front capture 3648×2736 saved, saved message shown (screenshot). |
| Build, signing and compatibility docs | Done | README (release builds, signing steps, outputs table, permissions), `docs/DEVICE_COMPATIBILITY.md`. |

### Not done in this phase
- No real release keystore was created. It must be the owner's own key with their own
  passwords; see README "Release signing".
- Not uploaded to Google Play; no Play pre-launch report.

---

## Phase 10 — Zoom slider (2026-12-13)

| Item | Status | Evidence |
|---|---|---|
| Continuous zoom slider across the camera's range | Tested (widget) | Dragging from 1× to 2.5× sets zoom 2.5× and shows "2.5×" (widget test). |
| 0.1× steps, log scale, snap to lens marks | Tested (unit) | 1.5×, 2.5×, 4.2×, 7.7× all reachable exactly; a position next to 2× snaps to 2×; 0.6→1× and 3→5× take equal track length; range ends kept exactly. |
| Mark labels jump to that zoom | Tested (widget) | Existing preset test: tapping the 2× mark sets zoom 2.0. |
| Pinch keeps the slider in sync | Tested (widget) | After a pinch, slider position and value label match the camera's zoom. |
| TalkBack | Tested (widget) | Adjustable node "Zoom", value "1×", increase/decrease to 1.1×/0.9×; increase action sets 1.1×. |
| On a real phone (feel, snap haptic, lens switching while dragging) | **Not tested** | The user skipped the phone check for this phase. |

### Problem found and fixed
- Material `Slider` semantics trip a framework assertion
  (`identical(childRenderObject, parentRenderObject)`) when another route covers the camera
  screen (found by the existing route-cover widget test). The slider's own semantics are
  excluded and replaced by an equivalent adjustable `Semantics` node; covered by the TalkBack test.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 127/127 passed
- Release APK (arm64, signed with the owner's key) builds: 17.2 MB

---

## Phase 11 — Pose match (2026-12-13)

| Item | Status | Evidence |
|---|---|---|
| Reference pose detected on the device | Tested (S23 FE, release) | Log: `Reference pose: found (736x981)`. Emulator: an image without a person returns no pose (device test). |
| Live pose from the camera | Tested (S23 FE, release; emulator) | Phone log: first result with 33 landmarks; 75 ms per detection once warm. Emulator device test: results on both cameras (12.0/s and 5.8/s), well-formed landmarks, none after detection is turned off. |
| Match %, hints, 0% opacity and hidden reference | Tested (widget); confirmed by the user on the phone ("Works now") | Widget tests: 100% when the person stands on the overlay, lower score + "Move left in the frame" when shifted, moving the overlay changes the target, opacity 0 and hidden keep the score, no-person states. |
| Score maths | Tested (unit) | Identical pose = 100, raised arm lowers that limb, 90° limb = 0 shape, shift/scale hints, hidden limbs count against, overlay transform (letterbox, offset, scale, rotation). |
| Never in the photo | Tested (S23 FE) | 4080×3060 photo taken with pose match running and inspected: no skeleton, badge or overlay. |
| Full-size capture with the analysis stream | Tested (S23 FE, emulator) | 4080×3060 on the phone; the device test captures full-size on every emulator camera, and RAW + pose opens and captures. |
| Turn off / skeleton toggle | Tested (widget) | Off: no analysis stream, badge or detection; turning on reopens with pose. Skeleton toggle hides it and is remembered. |
| Offline | Checked (superseded in Phase 12) | Release APK permissions (aapt2): CAMERA, WAKE_LOCK, RECEIVE_BOOT_COMPLETED, FOREGROUND_SERVICE, app-private receiver permission. No INTERNET or ACCESS_NETWORK_STATE. Phase 12 adds INTERNET for ads. |
| Device test suite on the S23 FE | **Not run** | `pose_device_test.dart` ran on the emulator only. |
| Pose match on other phones, or with RAW on the phone | **Not tested** | |

### Problems found and fixed
- **Release build crashed on start (emulator):** R8 removed WorkManager's Room database
  (`WorkDatabase_Impl`, pulled in by ML Kit). Fixed with a keep rule in `proguard-rules.pro`.
- **Reference detection failed in release only (phone):** a NullPointerException inside ML
  Kit's initialisation, because R8 renamed classes ML Kit loads by name. Fixed with keep rules
  for ML Kit and its component registrars. Debug builds (used by all automated tests) aren't
  shrunk, so only the phone test with the release build caught it.
- **Late results after "off" (emulator):** a result in flight could still reach Flutter after
  detection was turned off; it is now dropped on the main thread.
- **Slow first detection:** the model takes 1.5–3.7 s to load on the emulator (1.2 s on the
  phone); the device test now waits for warm-up.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 145/145 passed
- Kotlin unit tests: 37/37 passed (5 new in `PoseMathTest`)
- `pose_device_test.dart` on the emulator: 3/3 passed
- APK size: arm64 34.4 MB (was 17.2 MB)

## Phase 12 — Ads and free/Pro split (2026-12-14)

Ads use Google's sample AdMob IDs (test ads, no revenue) until the real AdMob app and unit IDs
are passed at build time (README, "Ads").

| Item | Status | Evidence |
|---|---|---|
| Free: 3 pose-match sessions a day, reset next day | Tested (unit, widget) | Fake clock: 4th session refused, new day allows again. Widget: each camera visit with a reference uses one. |
| Locked pose match → rewarded video unlocks 1 hour | Tested (widget, fake ads) | Locked badge, no detection; tap → sheet → watched video → detection starts, "unlocked for 1 hour"; no video available → stays locked with a message. Expiry after 1 hour (unit). |
| Manual ISO/shutter/focus and RAW need Pro | Tested (widget) | Free: lock + Pro sheet, RAW preference not changed. Pro: no lock. |
| Banners on home and gallery only; none for Pro | Tested (widget, fake ads) | Banner present on free home and gallery, removed when Pro turns on, never on the camera screen; banner only as tall as the ad. |
| Full-screen ad pacing | Tested (unit, widget) | Only after a photo was taken in that camera visit, at most once per 3 minutes; Pro never triggers it. |
| Free version shows 5 recent references | Tested (widget) | 7 stored → 5 shown + "+2 Pro" tile. |
| Consent form (EEA/UK) and "Ad privacy choices" | Implemented; Settings entry tested with a fake | The UMP form itself needs the real AdMob app with a configured privacy message; not tested. |
| Ads in the signed release build | Tested (emulator, Google test ads) | x86_64 release APK: SDK starts ("request is sent from a test device"), adaptive test banner on home, interstitial test ad after leaving the camera with a photo, closing it returns to PoseCam, no ads on the camera screen, no crash. |
| Rewarded video on a device | **Not tested** | Covered by widget tests with a fake ad service only. |
| Phone (S23 FE) | **Not tested** | Phone not connected this phase. |
| Release permissions | Checked (aapt2) | CAMERA, INTERNET, ACCESS_NETWORK_STATE, AD_ID, ACCESS_ADSERVICES_AD_ID / _ATTRIBUTION / _TOPICS, WAKE_LOCK, FOREGROUND_SERVICE, app-private receiver permission. RECEIVE_BOOT_COMPLETED is no longer declared. Settings and README list them. |
| Subscription purchase | Implemented in Phase 13 | See below. |

### Problems found and fixed
- **Home screen disappeared on the free version (widget test):** the banner was wrapped in a
  `Center`, which takes all the height a bottom bar allows, leaving the page no room. The
  banner is now only as tall as the ad, and a test checks it.

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 159/159 passed (14 new in `monetization_test.dart`)
- Release APK sizes: arm64 38.7 MB, armeabi-v7a 32.7 MB, x86_64 41.1 MB (arm64 was 34.4 MB)

## Phase 13 — PoseCam Pro subscription (2026-12-14)

| Item | Status | Evidence |
|---|---|---|
| Plans and prices from Play offers | Tested (unit) | One plan per base plan, lowest first payment kept, monthly before yearly, "Save 44%" for ₹999/year vs ₹149/month, "1 week free", "₹49.00 for the first 3 months". |
| Pro sheet: buy, pending, failed, cancelled | Tested (widget, fake Play) | Buying turns Pro on, closes the sheet and says "Welcome to PoseCam Pro"; pending stays free with a message; a failure shows Play's message; cancel shows nothing. Renewal terms are shown with the prices. |
| Restore purchase | Tested (widget, fake Play) | Found → Pro; none → "No PoseCam Pro subscription found"; Play unreachable → message, nothing changed. |
| Expiry and offline | Tested (unit, fake Play) | Play reports no subscription → Pro off and ads back; Play unreachable → cached Pro kept. |
| Simulate Pro (debug) separate from purchase | Tested (unit) | Survives a Play check reporting no subscription. |
| Pro users: "active" and Manage subscription | Tested (widget) | Opens Google Play's subscription page (the link itself not opened in tests). |
| Real purchase through Google Play | **Not tested** | Needs the app on a Play Console testing track with `posecam_pro` created and a license-test account (README, "PoseCam Pro"). |
| Release build without Google Play billing | Tested (emulator) | x86_64 release APK on an image without Play billing ("billing API version 3 is not supported"): app starts, stays free, Pro sheet shows "Google Play isn't available on this device…", Restore says it couldn't reach Google Play, no crash. Release APK declares `com.android.vending.BILLING` (aapt2). |
| Phone (S23 FE) | **Not tested** | Phone not connected. |

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 171/171 passed (12 new in `billing_test.dart`)
- Release APK sizes: arm64 39.2 MB, armeabi-v7a 33.2 MB, x86_64 41.6 MB

## Phase 14 — Publishing preparation (2026-12-14)

| Item | Status | Evidence |
|---|---|---|
| App bundle for Play | Built | `app-release.aab` 85.6 MB (upload size; Play serves per-device splits, about 25–39 MB). Signed with the release key; contains the R8 mapping (`proguard.map`) and native symbol tables for readable crash reports. targetSdk 36, minSdk 29, version 1.0.0 (1). |
| Real AdMob IDs from `ads.json` | Checked | `POSECAM_REQUIRE_REAL_ADS=true` without IDs fails and names each missing ID; with non-sample IDs passed through `--dart-define-from-file`, the bundle builds (throwaway IDs, bundle deleted). `ads.json` is git-ignored. |
| Privacy policy | Written | `docs/privacy-policy.md`, for GitHub Pages; Settings > Privacy policy opens it (widget test). Placeholders for developer name and support email must be filled in. Page not live until Pages is turned on. |
| Store listing, Data safety, content rating answers | Written | `docs/store/listing.md`, `docs/store/play-console-answers.md`. Text lengths checked against Play's limits (name 30/30, short description 79/80). |
| Store graphics | Made | 512 px icon (from the launcher vector), 1024×500 feature graphic, four 1080×2160 screenshots from the emulator (debug build with Simulate Pro, so no test ads). |
| `tool/build_release.ps1` | **Not run** | Needs `ads.json` with real IDs. Its two build commands were run separately. |
| Upload to Play Console | **Not done** | Needs the developer account (checklist in `docs/store/PUBLISHING.md`). |

### Automated test results
- `flutter analyze`: no issues
- `flutter test`: 172/172 passed
