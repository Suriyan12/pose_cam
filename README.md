# PoseCam

Offline Android camera for recreating reference photos: a transparent reference image
is overlaid on a native Camera2 preview; captures come from the Camera2 still pipeline
and never include the overlay.

**Status:** Phase 8 complete (tested on a Samsung Galaxy S23 FE): native Camera2 engine (camera discovery, live preview,
camera switching, full-resolution still capture, MediaStore saving, lifecycle handling),
the camera screen, and the reference overlay (system photo picker, preview, recents,
opacity, drag, pinch, rotate, reset, lock, hide, full-screen view), and professional
controls shown only where the camera supports them (zoom, tap/long-press focus and AE/AF lock,
exposure compensation, ISO, shutter, manual focus, white balance incl. Kelvin on Android 16,
flash/torch, timer, grids, capture resolution), optional RAW (DNG) capture, and an in-app
view of PoseCam's photos, plus Settings & About and the final dark design system. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and
[docs/VERIFICATION.md](docs/VERIFICATION.md).

## Requirements

- Flutter 3.44.x (Dart 3.12)
- JDK 17+ (Android Studio's bundled JBR 21 works)
- Android SDK platform 36, build-tools 36.x
- Device or emulator running Android 10 (API 29) or newer

## Build

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
```

APKs are written to `build/app/outputs/flutter-apk/`.

## Testing

```
flutter test                                   # Dart unit + widget tests
cd android && ./gradlew :app:testDebugUnitTest # Kotlin unit tests
```

On-device integration tests need a device/emulator with a camera. Run them with
`flutter drive`: the host driver grants the CAMERA permission over adb (Flutter tests cannot
answer the system dialog, and `flutter test integration_test` reinstalls the app, losing any
earlier grant).

```
export ADB=/path/to/platform-tools/adb    # if adb is not on PATH
export ANDROID_SERIAL=<device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/camera_engine_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_flow_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/pro_controls_device_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/storage_device_test.dart -d <device-id>
```

## Release signing

Create `android/key.properties` (git-ignored, never commit it):

```
storeFile=/absolute/path/to/posecam-release.jks
storePassword=...
keyAlias=posecam
keyPassword=...
```

Without this file, release builds are signed with the debug key and must not be
distributed.

## Build notes

- `kotlin.incremental=false` is set in `android/gradle.properties`. Kotlin incremental
  caches fail when plugin sources (pub cache on `C:`) and the build directory are on
  different Windows drives.
- `androidx.core` is pinned to 1.18.0: 1.19.x requires compileSdk 37 / AGP 9.1, newer
  than Flutter 3.44's template (AGP 9.0.1, compileSdk 36).

## Permissions

`CAMERA` only. No storage permission, no `INTERNET` in release builds.
