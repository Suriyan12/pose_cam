# PoseCam — Feature Verification Log

Every row records a test that was actually executed, with its evidence. Status values:
**Tested** (implemented and verified), **Implemented, not tested**, **Unsupported on tested
hardware**, **Not implemented**.

## Test devices

| Device | Android | Notes |
|---|---|---|
| Emulator `Pixel_8_Pro` (x86_64, 16 KB pages) | API 37 | Camera 10 = back "virtual scene" (LIMITED, 1280×960 max JPEG, RAW yes, manual sensor no). Camera 1 = front emulated (FULL, 1920×1440 max JPEG, manual sensor yes, RAW yes). Software HAL: **not representative of image quality.** |
| Physical device | — | **None tested yet.** |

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
