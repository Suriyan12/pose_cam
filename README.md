# PoseCam

Android camera for recreating reference photos: a transparent reference image
is overlaid on a native Camera2 preview; captures come from the Camera2 still pipeline
and never include the overlay.

**Status:** Phase 12 complete (ads and free/Pro split, with Google's test ads); Phase 11 (tested on a Samsung Galaxy S23 FE and the Android emulator).

## Features

- **Reference overlay:** choose any photo with the system photo picker (no storage
  permission). Adjust opacity, drag, pinch to scale, rotate, reset, lock, hide, or view it
  full screen. Recent references are kept on the device. The overlay is drawn only on
  screen and is never part of a saved photo.
- **Pose match:** PoseCam finds the pose of the person in the reference and of the person in
  front of the camera, and shows a live "87% match" score with hints such as "Step back". It
  works at any overlay opacity, including 0% or hidden. An optional skeleton shows each limb in
  green, yellow or red. Detection runs on the phone (bundled model, no network), and the score
  and skeleton are never saved in photos. It can be turned off in Settings.
- **Native Camera2 capture:** real still pipeline at each camera's largest supported size,
  with focus lock and AE precapture before each shot. JPEG at quality 100. Optional RAW (DNG)
  alongside the JPEG.
- **Professional controls, shown only when the camera supports them:**
  - zoom slider in 0.1× steps (e.g. 1.5×, 2.5×) with snap-to-lens marks, plus pinch to zoom;
  - tap to focus/meter, long-press for AE/AF lock;
  - exposure compensation;
  - manual ISO and shutter (ISO or shutter priority on Android 16 where supported);
  - manual focus distance;
  - white balance presets, plus Kelvin on Android 16 where supported;
  - flash and torch;
  - self-timer, composition grids, capture aspect and resolution.
- **Photos:** saved to `Pictures/PoseCam` through MediaStore with unique names and correct
  EXIF orientation. In-app viewing and deleting of PoseCam's own photos, plus a shortcut to the system gallery.
- **Private photos:** no account and no analytics. Photos, reference images and camera frames
  never leave the device; pose detection runs on the device. The only runtime permission is
  `CAMERA`.
- **Free with ads, or Pro:** the free version shows Google AdMob ads (banner on home and
  gallery, at most one full-screen ad every 3 minutes after leaving the camera having taken a
  photo, and an optional rewarded video). Never on the camera while shooting. Free includes
  3 pose-match sessions a day (a rewarded video unlocks 1 hour more) and the 5 most recent
  references. PoseCam Pro (subscription, Phase 13) removes ads and adds unlimited pose match,
  manual ISO/shutter/focus, RAW and all recent references.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md),
[docs/VERIFICATION.md](docs/VERIFICATION.md) (every claim with its test evidence) and
[docs/DEVICE_COMPATIBILITY.md](docs/DEVICE_COMPATIBILITY.md).

## Requirements

- Flutter 3.44.x (Dart 3.12)
- JDK 17+ (Android Studio's bundled JBR 21 works)
- Android SDK platform 36, build-tools 36.x or newer
- Device or emulator running Android 10 (API 29) or newer

## Build

```
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

### Release builds

```
flutter build apk --release --split-per-abi   # one APK per CPU type (sideloading)
flutter build appbundle --release             # .aab for Google Play
```

Outputs:

| File | Size* | For |
|---|---|---|
| `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` | 34.4 MB | Almost all phones from 2017 on |
| `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` | 28.0 MB | Older 32-bit phones |
| `build/app/outputs/flutter-apk/app-x86_64-release.apk` | 36.4 MB | Emulators / x86 devices |
| `build/app/outputs/bundle/release/app-release.aab` | not re-measured | Upload to Google Play |

\*Measured after Phase 11. About 17 MB of each APK is the on-device pose model and its native
library. A plain `flutter build apk --release` builds one "fat" APK containing all three CPU types. Release builds are shrunk with R8. The mapping file for
de-obfuscating crash traces is at `build/app/outputs/mapping/release/mapping.txt`; keep it
with each release.

Split APKs get distinct version codes (`1001` armeabi-v7a, `2001` arm64-v8a, `4001`
x86_64 for version `1.0.0+1`). Bump `version:` in `pubspec.yaml` for every release.

Install a split APK over USB:

```
adb install build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

## Release signing

Release builds must be signed with your own private key. **Never commit the keystore or
its passwords.** `key.properties`, `*.jks` and `*.keystore` are git-ignored.

1. Create a keystore once, outside the repository, and choose your own passwords when
   prompted (keytool ships with Android Studio in `jbr/bin`):

   ```
   keytool -genkeypair -v -keystore ~/posecam-release.jks -storetype PKCS12 \
     -alias posecam -keyalg RSA -keysize 4096 -validity 10000
   ```

   Back up the `.jks` file and its passwords somewhere safe. Every future update must be
   signed with the same key (for Play, enrol in Play App Signing).

2. Provide the credentials in **one** of these two ways:
   - **File:** copy `android/key.properties.example` to `android/key.properties` and fill
     it in. Relative paths are resolved from `android/`.
   - **Environment:** set `POSECAM_STORE_FILE`, `POSECAM_STORE_PASSWORD`,
     `POSECAM_KEY_ALIAS` and `POSECAM_KEY_PASSWORD`, for example from CI secrets or a
     password manager. The environment is used only when `android/key.properties` is absent.

3. Build with the key required, so a missing key fails the build instead of silently
   falling back to the debug key:

   ```
   POSECAM_REQUIRE_RELEASE_KEY=true flutter build apk --release --split-per-abi
   ```

   PowerShell: `$env:POSECAM_REQUIRE_RELEASE_KEY='true'; flutter build apk --release --split-per-abi`

4. Check the signature:

   ```
   apksigner verify --print-certs build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
   ```

Without credentials (and without the "require" flag), release builds are signed with the
**debug key** and print a warning. They're fine for local testing, but must not be
distributed. Incomplete credentials or a missing keystore file always fail the build.

## Testing

```
flutter test                                   # Dart unit + widget tests
cd android && ./gradlew :app:testDebugUnitTest # Kotlin unit tests
```

On-device integration tests need a device or emulator with a camera. Run them with
`flutter drive`: the host driver grants the CAMERA permission over adb. Flutter tests
can't answer the system dialog, and `flutter test integration_test` reinstalls the app,
losing any earlier grant. `flutter drive` uninstalls the app when it finishes; photos in
`Pictures/PoseCam` are kept.

```
export ADB=/path/to/platform-tools/adb    # if adb is not on PATH
export ANDROID_SERIAL=<device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/camera_engine_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_flow_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/pro_controls_device_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/storage_device_test.dart -d <device-id>
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/pose_device_test.dart -d <device-id>
```

## Build notes

- `kotlin.incremental=false` is set in `android/gradle.properties`. Kotlin incremental
  caches fail when plugin sources (pub cache on `C:`) and the build directory are on
  different Windows drives.
- `androidx.core` is pinned to 1.18.0: 1.19.x requires compileSdk 37 / AGP 9.1, newer
  than Flutter 3.44's template (AGP 9.0.1, compileSdk 36).

## Ads (AdMob)

- Builds use Google's **sample** AdMob IDs (test ads, no revenue) until real ones are passed:
  ```
  flutter build apk --release --split-per-abi -Pposecam.admobAppId=ca-app-pub-XXXX~YYYY \
    --dart-define=POSECAM_AD_BANNER=ca-app-pub-XXXX/1 \
    --dart-define=POSECAM_AD_INTERSTITIAL=ca-app-pub-XXXX/2 \
    --dart-define=POSECAM_AD_REWARDED=ca-app-pub-XXXX/3
  ```
  The app ID can also come from the `POSECAM_ADMOB_APP_ID` environment variable; Gradle warns
  when a release build still uses the sample app ID. Debug builds always use the sample unit IDs
  (clicking your own live ads can get the AdMob account suspended).
- Consent: Google's UMP consent form is shown at start where the law requires it (EEA, UK,
  Switzerland); Settings shows "Ad privacy choices" there. The form's messages are configured in
  the AdMob console (Privacy & messaging).
- Pro users (or "Simulate Pro" in debug builds) make no ad requests and the SDK is not started.

## Permissions

- **Runtime:** `CAMERA` only. No storage, location or microphone permission.
- **For ads (free version):** `INTERNET`, `ACCESS_NETWORK_STATE`, `com.google.android.gms.permission.AD_ID`
  and Android's ad-services permissions (`ACCESS_ADSERVICES_AD_ID`, `_ATTRIBUTION`, `_TOPICS`),
  declared by the Google Mobile Ads SDK. Granted at install without a prompt. Users can reset or
  delete their advertising ID in Android settings.
- **Added by the pose library:** `WAKE_LOCK` and `FOREGROUND_SERVICE`, declared by WorkManager,
  which Google's ML Kit uses for background housekeeping.
- **Manifest:** release APKs also declare
  `com.posecam.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. AndroidX adds this automatically:
  it's a signature-level permission private to the app, users never see it, and it grants
  nothing to other apps.
