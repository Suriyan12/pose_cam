# PoseCam — Device Compatibility

PoseCam reads each camera's capabilities at runtime (Camera2 `CameraCharacteristics`) and
shows only the controls the hardware supports. Nothing is emulated or faked: if a phone
doesn't support a feature, its control isn't shown. Evidence for every "tested" claim
is in [VERIFICATION.md](VERIFICATION.md).

## Minimum requirements

| Requirement | Value | Why |
|---|---|---|
| Android version | 10 (API 29) or newer | Scoped storage: saving to `Pictures/PoseCam` through MediaStore needs no storage permission. |
| Target SDK | 36 (Android 16) | |
| Camera | Any Camera2 camera; `LEGACY` hardware level gets only basic controls | |
| CPU | arm64-v8a, armeabi-v7a, x86_64 | One split APK per CPU type, or the App Bundle. |
| Permission | `CAMERA` | The only runtime permission. |

## Tested devices

| Device | Android | Result |
|---|---|---|
| Samsung Galaxy S23 FE (SM-S711B, Exynos 2200) | 16 (API 36) | All four on-device suites pass; release-signed APK smoke-tested (capture on main and front cameras). Details below. |
| Android Emulator, Pixel 8 Pro image (x86_64) | 17 (API 37) | All suites pass. Its software camera is **not** representative of image quality or colour. |

No other physical devices have been tested.

## Features and when they're available

| Feature | Requires | S23 FE | Emulator |
|---|---|---|---|
| Live preview, still capture, camera switching | Any Camera2 camera | ✅ all 4 public cameras | ✅ |
| Full-resolution stills | Largest size from `getOutputSizes(JPEG)` | ✅ 12.5 MP main, 12 MP ultra-wide, 10 MP front | ✅ |
| High-resolution ("HR") sizes, e.g. 50 MP | Phone lists them in `getHighResolutionOutputSizes` | ❌ phone offers none to apps (see below) | ❌ |
| Zoom presets and pinch zoom | `CONTROL_ZOOM_RATIO_RANGE` (Android 11+), otherwise crop-region zoom | ✅ 0.6×–8×, lens switching handled by the phone | ✅ |
| Tap to focus / meter | AF / AE metering regions | ✅ | ✅ (front) |
| Manual focus distance | `MANUAL_SENSOR` + min focus distance > 0 | ✅ | ✅ (front) |
| Manual ISO and shutter | `MANUAL_SENSOR` | ✅ ISO 50–3200, 1/11765 s – 1/10 s | ✅ (front) |
| ISO / shutter priority AE | Android 16 + `CONTROL_AE_AVAILABLE_PRIORITY_MODES` | ❌ not offered by the phone; manual ISO freezes the shutter instead | ❌ |
| White balance presets | `CONTROL_AWB_AVAILABLE_MODES` | ✅ | ✅ |
| Kelvin white balance | Android 16 + `COLOR_CORRECTION_COLOR_TEMPERATURE_RANGE` | ❌ not offered | ⚠️ offered, colour not representative |
| Flash (auto/on) and torch | `FLASH_INFO_AVAILABLE` | ✅ back camera (modes tested; firing not watched by hand) | ❌ |
| RAW (DNG) | `RAW` capability | ✅ 4080×3060 DNG | ✅ |
| Self-timer, grids, aspect ratios | None (app features) | ✅ | ✅ |
| Pose match (live score + skeleton) | A small YUV stream next to preview + JPEG | ✅ back and front; ~75 ms per detection once warm (release) | ✅ ~6–12 results/s |

## Galaxy S23 FE: hardware vs. what apps can use

| Camera | Spec | Available to PoseCam |
|---|---|---|
| Main | 50 MP Samsung GN3, f/1.8, 23 mm, OIS | **12.5 MP** (4080×3060). The sensor combines 4 pixels into 1 (Tetracell binning). |
| Telephoto | 8 MP, 3×, f/2.4, 76 mm | Used automatically from 3× zoom. Photos are saved at 4080×3060, with detail from the 8 MP sensor. |
| Ultra-wide | 12 MP, f/2.2, 13 mm | 12 MP at 0.6× (or as camera 2) |
| Front | 10 MP, f/2.4 | 10 MP (3648×2736) |

**Why not 50 MP?** The 8160×6120 mode appears only in a private Samsung metadata tag, not in
Android's public camera APIs. A direct test requesting 8160×6120 was accepted by the camera
but returned a 1920×1440 image. Android's official maximum-resolution mode was refused.
Third-party camera apps on this phone are limited to 12.5 MP. PoseCam doesn't offer an
option that would produce a smaller or upscaled image under a "50 MP" label. On phones that
publish high-resolution sizes to apps, PoseCam lists them automatically as "HR".

## Measured performance (S23 FE, release build)

| Metric | Result |
|---|---|
| Cold start (`am start -W`, TotalTime) | 287–473 ms (test-signed build: 388–911 ms) |
| Shutter press → JPEG | 0.39–1.67 s, including AF lock and AE precapture |
| JPEG → saved in MediaStore | 59–225 ms |
| Photo size, main camera | 5–8 MB per 12.5 MP JPEG at quality 100 |

## Known limitations

- **Phone-maker restrictions:** some phones keep their highest-resolution modes, night
  modes or extra lenses for the built-in camera app. PoseCam can only use what the phone
  exposes through the public Camera2 API.
- **Shutter latency:** PoseCam runs a full focus and exposure sequence before each still,
  which is slower than most phone makers' own camera apps.
- **Untested hardware paths:** these are implemented, but no tested device needed them:
  - ISO/shutter priority AE (Android 16);
  - Kelvin colour accuracy on real hardware;
  - the high-resolution and RAW session fallbacks.
- **Video** isn't supported (stills only).
