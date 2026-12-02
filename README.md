# PoseCam

Offline Android camera for recreating reference photos: a transparent reference image
is overlaid on a native Camera2 preview; captures come from the Camera2 still pipeline
and never include the overlay.

**Status:** Phase 2 complete: native Camera2 engine (camera discovery, live preview,
camera switching, full-resolution still capture, MediaStore saving, lifecycle handling),
reachable from the home screen's "Camera engine test" screen. The reference overlay and
pro controls are not implemented yet. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and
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

On-device engine tests need a device/emulator with a camera, and the CAMERA permission
granted beforehand (Flutter tests cannot answer the system permission dialog):

```
adb shell pm grant com.posecam.app android.permission.CAMERA
flutter test integration_test/camera_engine_test.dart -d <device-id>
```

Install the app once (`flutter run` or `flutter install`) before granting the permission.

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
