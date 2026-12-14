# Play Console forms: suggested answers

These follow what the app's code and its libraries actually do (Phase 14, version 1.0.0). You
submit the forms and are responsible for them, so read each answer before using it. If you add
SDKs or features later, update the forms.

## App content > Privacy policy

`https://suriyan12.github.io/pose_cam/privacy-policy.html` (after GitHub Pages is turned on and
the `[DEVELOPER NAME]` / `[SUPPORT EMAIL]` placeholders in `docs/privacy-policy.md` are filled in).

## App content > Ads

**Yes, my app contains ads.**

## App content > App access

**All functionality is available without special access.** (No login. Pro features are behind a
subscription; reviewers can see them locked. If review asks, add a license tester account so they
can subscribe for free.)

## App content > Target audience and content

- Target age groups: **18 and over** (or 16–17 and 18+). Do **not** select any age under 13:
  that puts the app under the Families policy, which requires a certified ad SDK setup and
  child-directed ad settings.
- "Could your app unintentionally appeal to children?": **No**.

## App content > Content rating (IARC questionnaire)

- Category: **Utility, productivity, communication or other** (camera app).
- Violence, sexual content, profanity, drugs, gambling: **No** to all.
- User-generated content shared with other users / user interaction: **No** (photos stay on the
  phone; nothing is shared through the app).
- Shares the user's location with other users: **No**.
- Allows purchases of digital goods: **Yes** (PoseCam Pro subscription).
- Expected rating: Everyone / PEGI 3 / IARC 3+ (ads are rated separately by Google).

## App content > Data safety

**Does your app collect or share any of the required user data types?** Yes (because of the
Google Mobile Ads SDK and Google Play Billing).

**Is all of the user data collected by your app encrypted in transit?** Yes (the Google SDKs use
HTTPS).

**Do you provide a way for users to request that their data is deleted?** The app itself stores
no data off the phone. Answer per Play's current wording: data collected by Google's SDKs is
managed under Google's policies; on-device data is removed by uninstalling.

Data types, based on Google's published guidance for the Google Mobile Ads SDK
(https://developers.google.com/admob/android/privacy/play-data-disclosure):

| Data type | Collected | Shared | Processed ephemerally | Required or optional | Purposes |
|---|---|---|---|---|---|
| Location > Approximate location (from IP address) | Yes | Yes | No | Required | Advertising or marketing; Analytics; Fraud prevention, security and compliance |
| App activity > App interactions | Yes | Yes | No | Required | Advertising or marketing; Analytics; Fraud prevention, security and compliance |
| App info and performance > Diagnostics | Yes | Yes | No | Required | Advertising or marketing; Analytics; Fraud prevention, security and compliance |
| Device or other IDs (advertising ID, app set ID) | Yes | Yes | No | Required | Advertising or marketing; Analytics; Fraud prevention, security and compliance |
| Financial info > Purchase history (subscription status from Google Play) | Yes | No | No | Optional | App functionality |

Not collected: photos and videos (they stay on the phone and are never sent), personal info
(name, email, address), contacts, messages, audio, health, files, web history, precise
location.

"Collected" in Play's sense means data sent off the device. PoseCam's own code sends nothing;
every "Yes" above comes from Google's SDKs. Check the AdMob page linked above when filling the
form, in case Google has updated its list.

## App content > Advertising ID

**Yes**, the app uses the advertising ID. Purpose: **Advertising or marketing** (and Analytics
and Fraud prevention, as listed by AdMob). The manifest declares
`com.google.android.gms.permission.AD_ID` through the ads SDK.

## App content > Government apps, financial features, health

Not a government app; no financial features; no health features. Answer **No** / **None**.

## Monetisation setup

- **Products > Subscriptions**: `posecam_pro` with base plans (see README, "PoseCam Pro").
- **Payments profile**: needed before you can sell; set up under Play Console > Settings >
  Payments profile (bank account, tax info; in India, PAN and GST if you have it).
- **AdMob**: link the AdMob app to the Play listing once it's published (AdMob > Apps > App
  settings > Add app store details), and set up the **Privacy & messaging > GDPR** message, which
  the app shows in the EEA/UK.
