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
