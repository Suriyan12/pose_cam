# Publishing PoseCam on Google Play: checklist

Do these in order. Steps marked **(you)** need your accounts, money or legal details; the rest
are commands in this repo.

## 1. Decide on the upload key (you)

Play App Signing re-signs the app for users with a key Google keeps; your own key becomes the
**upload key**. Your current key (`C:\Users\Tychons\posecam-release.jks`) works. Its certificate
has a typo in the organisation ("SR soultions") and `C="+91"`; users never see these, but if you
want a clean key, create it **before the first upload** (see README, "Release signing") and point
`android/key.properties` at it. A lost upload key can be reset through Play support; a lost key
without Play App Signing cannot. Back the key file and passwords up somewhere safe.

## 2. Accounts (you)

1. **Google Play Console** developer account (one-time US$25). Personal accounts created after
   November 2023 must run a **closed test with at least 12 testers for 14 days** before they can
   publish to production; plan for that.
2. **Payments profile** in Play Console (bank account, tax details; PAN in India), needed to sell
   PoseCam Pro.
3. **AdMob** account (free), linked to the same Google account, with payment details for payouts.

## 3. AdMob setup (you)

1. AdMob > Apps > Add app > Android, "not published yet" > name PoseCam.
2. Create three ad units: **Banner** (adaptive), **Interstitial**, **Rewarded**.
3. Copy `ads.example.json` to `ads.json` (git-ignored) and replace the four sample IDs with yours:
   the app ID (`~`) and the three unit IDs (`/`).
4. Privacy & messaging > **GDPR**: create and publish a consent message for the app (the app
   shows it to users in the EEA, UK and Switzerland).
5. After the app is live on Play, AdMob > App settings > link it to the store listing.

Until then, never tap your own live ads; use the debug build (always test ads) for testing.

## 4. Privacy policy page

1. Fill in `[DEVELOPER NAME]` and `[SUPPORT EMAIL]` in `docs/privacy-policy.md` (you), commit
   and push.
2. GitHub repo > Settings > Pages > Source: **Deploy from a branch**, branch `main`, folder
   `/docs`. After a minute it is at
   https://suriyan12.github.io/pose_cam/privacy-policy.html (the app's Settings > Privacy policy
   opens this address).

## 5. Build the upload

1. Bump the version in `pubspec.yaml` for every upload (`1.0.0+1` → `1.0.1+2`; the number after
   `+` must always go up).
2. Run:
   ```powershell
   powershell -ExecutionPolicy Bypass -File tool\build_release.ps1
   ```
   It refuses to build without the release key or with any sample ad ID, and produces
   `build\app\outputs\bundle\release\app-release.aab` plus split APKs.
3. Smoke-test a release APK on your phone (ads show as real ads with a small "Ad" label; don't
   tap them).

## 6. Create the app in Play Console (you)

1. Create app: name "PoseCam", default language English, App, Free (the app is free with
   in-app purchases; "Free" cannot later be changed to "Paid").
2. **Testing > Internal testing**: create a release, upload `app-release.aab`, accept Play App
   Signing, add release notes (`docs/store/listing.md`), add yourself as a tester, roll out.
3. **Monetize > Subscriptions**: create `posecam_pro` and its base plans (README, "PoseCam Pro").
4. **Settings > License testing**: add your tester accounts; install from the internal testing
   link and buy Pro (free for testers) to check the purchase, restore and cancel flows.

## 7. Store listing and forms (you)

- Store listing: texts and graphics from `docs/store/listing.md` and `docs/store/graphics/`.
- App content forms: answers in `docs/store/play-console-answers.md` (privacy policy, ads, app
  access, target audience, content rating, Data safety, advertising ID).

## 8. Closed test, then production (you)

1. **Testing > Closed testing**: upload the same or a newer bundle, invite at least 12 testers
   (friends, family, an email list or Google Group) and keep the test running for 14 days.
2. Apply for production access when Play Console offers it, then create a production release.
   Start with a staged rollout (e.g. 20%) and watch Play Console > Quality > Android vitals for
   crashes.

## After launch

- Each update: bump the version, run the build script, upload to a testing track, then promote.
- Keep the Data safety form and privacy policy in line with any new SDK or feature.
