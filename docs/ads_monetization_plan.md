# PureFile — Comprehensive App-Wide Ads & Monetization Blueprint

> **Status:** Architecture & Implementation Plan  
> **App Version:** 1.0.0+  
> **Target Platforms:** Android & iOS  
> **Monetization Engine:** Google AdMob / Google Mobile Ads SDK + Google Play Billing (`in_app_purchase`)

---

## 1. Executive Summary & Core Philosophy

PureFile is built around **privacy, speed, and offline reliability**. Users choose PureFile over online web converters (like iLovePDF or Smallpdf) specifically because **files never leave their device**. 

To preserve user trust while maximizing revenue, our advertising strategy follows three strict golden rules:

1. **Utility First, Ads Second:** An ad must **never** interrupt or delay an active file operation (e.g. while selecting files, configuring options, or processing in isolates).
2. **Strict Privacy Shield:** PureFile's on-device processing guarantee remains absolute. Ad SDK network requests are completely isolated from user documents, file contents, and filenames.
3. **Instant Zero-Ad Pro Experience:** The instant a user purchases Pro (or restores a purchase), every ad slot in the app collapses to 0 height, all ad instances are disposed, and all background ad preloading is halted immediately via `isProProvider`.

---

## 2. Ad Formats & Revenue Potential

| Ad Format | Expected eCPM | User Impact | Placement Strategy | Primary Goal |
| :--- | :--- | :--- | :--- | :--- |
| **Anchored Adaptive Banner** | \$0.50 – \$2.00 | Very Low | Bottom of Home Screen, Tool Upload, and History | Steady, continuous impression baseline |
| **Native In-Feed Ad** | \$1.50 – \$4.00 | Low | Inside Home Grid (between categories) & Tool Done card | High engagement, blends into PureFile design |
| **Interstitial (Full-Screen)** | \$5.00 – \$15.00 | Medium | Natural completion points (after job done / saving) | Highest revenue generator per impression |
| **Rewarded Video** | \$15.00 – \$35.00 | Positive / Opt-in | "Unlock higher file limit / HD DPI for this job" | High eCPM + Drives free users to taste Pro |
| **App Open Ad** | \$8.00 – \$18.00 | Low to Medium | Cold app start (max once every 4 hours) | Captures active daily sessions |

---

## 3. Screen-by-Screen Placement Blueprint

### 3.1. Home Screen (`HomeScreen`)

The Home Screen is the central hub where users search, pick tools, and view Quick Access.

```
┌─────────────────────────────────────────┐
│ [PureFile Hero Header + Search + Quick] │
├─────────────────────────────────────────┤
│ PDF Tools Grid (Compress, Merge, Split) │
├─────────────────────────────────────────┤
│ [NATIVE AD CARD] (Styled as Tool Card)  │ <── Natural break between categories
├─────────────────────────────────────────┤
│ Image Tools Grid (Compress, Convert)    │
├─────────────────────────────────────────┤
│ ZIP & Other Tools                       │
├─────────────────────────────────────────┤
│ [ANCHORED ADAPTIVE BANNER]              │ <── Pinned to bottom (safe area aware)
└─────────────────────────────────────────┘
```

* **Slot H1 — Anchored Bottom Banner:**
  * **Format:** Adaptive Banner (320x50 up to screen width).
  * **Position:** Fixed at the bottom of the screen, elevated above the system navigation bar.
  * **Behavior:** Collapses completely if offline or when `isPro == true`.
* **Slot H2 — Native Tool-Styled Ad:**
  * **Format:** Custom Native Ad widget matching PureFile's `ToolCard` styling (16dp rounded corners, subtle border, theme-aware background).
  * **Position:** Displayed between the **PDF** category and **Image** category.
  * **Benefit:** Doesn't feel like an intrusive banner; looks like an integrated recommendation tile.

---

### 3.2. Tool Execution Flow (`ToolFlowScreen`)

The tool workflow has 5 distinct stages: `Pick` → `Ready` → `Running` → `Done` → `Failed`.

```
┌──────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│  1. Pick     │ ──> │  2. Ready    │ ──> │  3. Running  │ ──> │  4. Done     │
│  (Upload)    │     │  (Options)   │     │ (Isolates)   │     │  (Result)    │
└──────────────┘     └──────────────┘     └──────────────┘     └──────────────┘
       │                                         │                    │
 [Bottom Banner]                           [ZERO ADS ZONE]     [Interstitial] +
                                                               [Native Card]
```

#### Stage 1: Upload / Pick Stage (`_PickStage`)
* **Slot T1 — Bottom Anchored Banner:**
  * Displayed beneath the *"Pick files"* CTA.
  * Provides consistent ad exposure while user decides which files to browse.

#### Stage 2: Options / Ready Stage (`_ReadyStage`)
* **Policy:** Keep options unobstructed.
* If a banner is shown, it must stay anchored at the bottom without obscuring the *"Start"* action button or range text inputs.

#### Stage 3: Running / Isolate Processing Stage (`_RunningStage`)
* **STRICT RULE — ZERO ADS ZONE:**
  * **No banners, no interstitials, no popups during active processing.**
  * File processing runs in background Dart isolates (CPU/memory intensive). Showing ads here causes UI stutter, isolate starvation, and makes users worry that their data is being uploaded.

#### Stage 4: Result / Done Stage (`_DoneStage`) — **HIGHEST MONETIZATION VALUE**
The job is finished; the user has achieved their goal. This is the **optimal physiological milestone** for ad presentation.
* **Slot T2 — Job Completion Interstitial:**
  * **Trigger:** When user taps *"Save to Downloads"*, *"Share"*, or *"Done / Back to Home"*.
  * **Frequency Capping:** Max **1 interstitial per 3 minutes** OR **every 2 completed jobs** (whichever is less frequent).
* **Slot T3 — Native Result Banner:**
  * Placed directly below the *"Job Completed Successfully"* card and above the action buttons.
  * Displays a clean app install or product ad.

#### Stage 5: Error / Failed Stage (`_FailedStage`)
* **ZERO ADS ZONE:** If an operation fails, showing an ad infuriates the user. Never show ads on error screens.

---

### 3.3. Rewarded Video Strategy ("Pro Perks on Demand")

Rewarded ads create a **win-win exchange** where free users can temporarily unlock high-value capabilities without paying, while generating 10x-20x higher eCPMs.

```
┌────────────────────────────────────────────────────────┐
│  File Exceeds Free Limit (e.g., 68 MB > 50 MB Free)    │
├────────────────────────────────────────────────────────┤
│  Choose an option:                                     │
│                                                        │
│  [PRO: Upgrade to PureFile Pro ($9.99 Lifetime)]       │
│  — Instant unlimited 500 MB files forever              │
│                                                        │
│  [AD: Watch a Short Video to Process Once Free]        │
│  — Unlocks this 68 MB file for this single job         │
└────────────────────────────────────────────────────────┘
```

#### Key Rewarded Ad Opportunities:
1. **Large File Unlock:** Free limit is 50 MB. For files between 50 MB – 100 MB, offer: *"Watch a 15s video to process this file free"*.
2. **Ultra HD DPI in PDF-to-Image:** Free tier allows 1.0x & 2.0x DPI. Offer: *"Watch an ad to unlock 300 / 600 DPI Studio Quality for this export"*.
3. **Extra Signature Slot:** Free tier allows 1 saved signature. Offer: *"Watch an ad to save an additional signature"*.
4. **Batch Bonus:** Free tier allows 30 files in Merge PDF. Offer: *"Watch an ad to merge up to 50 files this time"*.

---

### 3.4. History Screen (`HistoryScreen`)

* **Slot HI1 — Native In-Feed Card:**
  * Embedded directly in the ListView of processed jobs (e.g. between the 3rd and 4th entry).
  * Styled with identical margins, border radius, and typography as history cards.
* **Slot HI2 — Bottom Banner:**
  * Standard adaptive anchored banner at the bottom of the list.

---

### 3.5. Scanner Screen (`ScanScreen`)

* **Camera Viewfinder:** **100% Ad-Free.** Never show overlays on active camera viewfinders.
* **Post-Capture Review Screen:** Bottom banner while user reviews pages and selects filters.
* **Post-Export:** Standard frequency-capped interstitial after multi-page PDF generation.

---

### 3.6. Vault Screen (`VaultScreen`) — **SPECIAL TRUST EXEMPTION**

* **Recommendation: Keep Vault 100% Ad-Free.**
* The Private Vault holds encrypted, biometrically-secured personal files. Showing advertising networks inside an encrypted vault destroys the psychological feeling of absolute privacy and bank-grade isolation.
* Instead of external ads, place a subtle internal **"PureFile Pro Security"** badge.

---

### 3.7. Settings Screen (`SettingsScreen`)

* **Top Section:** Prominent **"PureFile Pro — Remove Ads Forever"** gradient card.
* **Bottom Section:** Small anchored banner below about/licenses.

---

## 4. Technical Architecture & Implementation Plan

### 4.1. Dependencies
Add the official Google Mobile Ads plugin to `pubspec.yaml`:
```yaml
dependencies:
  google_mobile_ads: ^5.2.0
```

### 4.2. Android & iOS Platform Setup

#### Android (`android/app/src/main/AndroidManifest.xml`):
```xml
<manifest ...>
    <application ...>
        <!-- Sample AdMob App ID for testing — Replace with production ID -->
        <meta-data
            android:name="com.google.android.gms.ads.APPLICATION_ID"
            android:value="ca-app-pub-3940256099942544~3347511713"/>
    </application>
</manifest>
```

#### iOS (`ios/Runner/Info.plist`):
```xml
<key>GADApplicationIdentifier</key>
<string>ca-app-pub-3940256099942544~1458002511</string>
<key>SKAdNetworkItems</key>
<array>
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>cstr6suwn9.skadnetwork</string>
  </dict>
</array>
```

---

### 4.3. Ads Core Architecture (`lib/core/ads/`)

```
lib/core/ads/
├── ad_ids.dart             # Centralized unit IDs (Test vs Production switch)
├── ad_manager.dart         # Lifecycle, preloading, and frequency cap manager
├── ad_providers.dart       # Riverpod providers tied to isProProvider
└── widgets/
    ├── pf_banner_ad.dart   # Auto-sizing adaptive banner with Pro collapse
    └── pf_native_ad.dart   # PureFile themed native container
```

#### 1. Pro-Aware Reactive Banner Widget (`PfBannerAd`):
```dart
class PfBannerAd extends ConsumerStatefulWidget {
  const PfBannerAd({super.key});

  @override
  ConsumerState<PfBannerAd> createState() => _PfBannerAdState();
}

class _PfBannerAdState extends ConsumerState<PfBannerAd> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isPro = ref.watch(isProProvider);
    if (isPro) {
      _bannerAd?.dispose();
      _bannerAd = null;
      return;
    }
    _loadAd();
  }

  void _loadAd() {
    // Loads Adaptive Banner...
  }

  @override
  Widget build(BuildContext context) {
    final isPro = ref.watch(isProProvider);
    if (isPro || !_isLoaded || _bannerAd == null) {
      return const SizedBox.shrink(); // Collapses cleanly with zero footprint
    }
    return SizedBox(
      height: _bannerAd!.size.height.toDouble(),
      width: _bannerAd!.size.width.toDouble(),
      child: AdWidget(ad: _bannerAd!),
    );
  }
}
```

#### 2. Frequency-Capped Interstitial Logic:
```dart
abstract final class PfAdRules {
  static const Duration minInterstitialInterval = Duration(minutes: 3);
  static const int jobsBetweenInterstitials = 2;

  static bool shouldShowInterstitial({
    required bool isPro,
    required DateTime? lastShownTime,
    required int completedJobsCount,
  }) {
    if (isPro) return false;
    if (completedJobsCount % jobsBetweenInterstitials != 0) return false;
    if (lastShownTime != null &&
        DateTime.now().difference(lastShownTime) < minInterstitialInterval) {
      return false;
    }
    return true;
  }
}
```

---

## 5. Frequency Capping & UX Guardrails Summary

1. **Max Interstitials:** Never exceed **1 interstitial per 3 minutes**.
2. **Never on Back Pressed:** Interstitials should trigger when clicking a primary completion action ("Done", "Share"), never when a user is merely pressing Back to cancel.
3. **No Hidden Costs:** If a rewarded ad fails to load (e.g. offline), gracefully grant the user the single-use perk anyway so they aren't blocked from completing their work.
4. **Volume Control:** Ad audio must respect the device's silent/vibrate switch by default.
5. **No Flashy Annoyances:** Avoid vibrating banner ads or deceptive "Download" buttons that trick users into clicking.

---

## 6. Implementation Rollout Phases

* **Phase 1 (Immediate Baseline):**
  * Integrate `google_mobile_ads` SDK.
  * Implement `PfBannerAd` anchored at the bottom of `HomeScreen` and `_PickStage`.
  * Ensure full collapse when `isPro == true`.
* **Phase 2 (Milestone Monetization):**
  * Implement frequency-capped Interstitial Ad on `_DoneStage` (after successful PDF/Image job).
* **Phase 3 (Native & Rewarded):**
  * Add in-feed Native Ad between tool categories on `HomeScreen`.
  * Implement Rewarded Video for unlocking 100 MB large files and High-DPI exports.
* **Phase 4 (Refinement):**
  * Add App Open Ads for cold sessions (4h cooldown).
  * Run A/B test on frequency caps (2 mins vs 4 mins) to optimize retention vs eCPM.

---

## 7. Required AdMob Ad Units Checklist (For Future Production Setup)

When ready to switch from **Google Test Ads** to **Live Production AdMob Ads**, create the following ad units in the [Google AdMob Console](https://admob.google.com/):

### 7.1. AdMob App IDs (Required at App-Level)
You need to create your app in AdMob for each platform to get the App IDs:
* **Android App ID:** Format: `ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`
  * Add to `android/app/src/main/AndroidManifest.xml` under `<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="..."/>`
  * Add to `lib/core/ads/ad_ids.dart` in `_prodAndroidAppId`.
* **iOS App ID:** Format: `ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`
  * Add to `ios/Runner/Info.plist` under `<key>GADApplicationIdentifier</key><string>...</string>`
  * Add to `lib/core/ads/ad_ids.dart` in `_prodIosAppId`.

---

### 7.2. Ad Units To Create in AdMob Console

| # | Ad Unit Format | AdMob Format Type | Screen Placement & Trigger | Suggested Ad Unit Name | Dart Mapping in `lib/core/ads/ad_ids.dart` |
| :-: | :--- | :--- | :--- | :--- | :--- |
| **1** | **Adaptive Banner** | **Banner** (Standard / Adaptive) | Pinned bottom navigation on Home, Tool Flow (Upload & Done), History, and Settings | `PureFile_Android_Banner`<br>`PureFile_iOS_Banner` | `_prodAndroidBannerId`<br>`_prodIosBannerId` |
| **2** | **Job Completion Interstitial** | **Interstitial** | Triggered on job completion (`JobRunning` → `JobDone`), frequency-capped to max once every 3 min and 2 completed jobs | `PureFile_Android_Interstitial_Done`<br>`PureFile_iOS_Interstitial_Done` | `_prodAndroidInterstitialId`<br>`_prodIosInterstitialId` |
| **3** | **Native In-Feed Ad** | **Native Advanced** | Grid tile card between PDF and Image tool categories on the Home Screen | `PureFile_Android_Native_Home`<br>`PureFile_iOS_Native_Home` | `_prodAndroidNativeId`<br>`_prodIosNativeId` |
| **4** | **Rewarded Video Ad** | **Rewarded** | Optional opt-in to temporarily unlock Pro limits (e.g., 100 MB large files or 300+ DPI PDF export) | `PureFile_Android_Rewarded_Perk`<br>`PureFile_iOS_Rewarded_Perk` | `_prodAndroidRewardedId`<br>`_prodIosRewardedId` |
| **5** | **App Open Ad** *(Optional)* | **App Open** | Cold app launch (max once every 4 hours, disabled for Pro) | `PureFile_Android_AppOpen`<br>`PureFile_iOS_AppOpen` | `_prodAndroidAppOpenId`<br>`_prodIosAppOpenId` |

---

### 7.3. Quick Switch Guide: Moving from Test to Production

All ad IDs are centralized in a single configuration file: [`lib/core/ads/ad_ids.dart`](file:///d:/buff_app/purefile/lib/core/ads/ad_ids.dart).

To transition:
1. Open `lib/core/ads/ad_ids.dart`.
2. Set `useTestAds = false`:
   ```dart
   static const bool useTestAds = false;
   ```
3. Paste the generated AdMob Unit IDs into the respective `_prod...` constants:
   ```dart
   static const String _prodAndroidBannerId = 'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
   static const String _prodAndroidInterstitialId = 'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
   static const String _prodAndroidNativeId = 'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
   static const String _prodAndroidRewardedId = 'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
   static const String _prodAndroidAppOpenId = 'ca-app-pub-XXXXXXXXXXXXXXXX/YYYYYYYYYY';
   ```
4. Replace the test Application ID in `android/app/src/main/AndroidManifest.xml` with your real AdMob Android App ID (`ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`).
5. For iOS, replace the sample ID in `ios/Runner/Info.plist` with your real AdMob iOS App ID.


