# PureFile — Comprehensive App-Wide Ads & Monetization Blueprint

> **Status:** Implemented & Production-Aligned (v1.0.0+)  
> **App Version:** 1.0.0+  
> **Target Platforms:** Android & iOS  
> **Monetization Engine:** Google AdMob / Google Mobile Ads SDK + Google Play Billing (`in_app_purchase`)

---

## 1. Executive Summary & Core Philosophy

PureFile is built around **privacy, speed, and offline reliability**. Users choose PureFile over online web converters (like iLovePDF or Smallpdf) specifically because **files never leave their device**. 

To preserve user trust, maximize retention, and ensure healthy monetization, our advertising strategy follows four strict golden rules:

1. **Utility First, Zero-Interruption Flow:** An ad must **never** interrupt or delay an active file operation or screen transition. All full-screen/interstitial takeovers have been eliminated from tool execution pages and onboarding to eliminate user frustration and avoid landing page lockouts.
2. **Permanent Bounded Inline Placement for Non-Pro Users:** Rather than intrusive popups or screen-blocking overlays, free/non-Pro tool flows permanently embed a compact, bounded inline banner (320×50) positioned cleanly above primary action buttons (specifically above *"Pick files"* in `_PickStage`). This guarantees 100% viewability, eliminates accidental clicks, and provides reliable recurring revenue.
3. **Instant Zero-Ad Pro Experience with Zero Leftover Whitespace:** The instant a user purchases Pro (or restores a purchase), every ad slot in the app collapses to 0 height, margins/spacers vanish completely, and all background ad preloading is halted immediately via `isProProvider`. The UI expands to occupy the full canvas without empty gaps.
4. **Smart Frequency Capping on Secondary Screens:** Utility screens like Settings limit ad impressions to a strict frequency (e.g., maximum once every 3 visits for free users; zero for Pro users).

---

## 2. Ad Formats & Revenue Strategy

| Ad Format | Expected eCPM | User Impact | Placement Strategy | Primary Goal |
| :--- | :--- | :--- | :--- | :--- |
| **Dynamic Inline Banner** | \$0.80 – \$2.50 | Very Low / Natural | **Permanent standard for Non-Pro:** Embedded cleanly above *"Pick files"* in Tool Flow (`_PickStage`) | 100% viewability baseline while user prepares files; vanishes seamlessly for Pro |
| **Anchored Adaptive Banner** | \$0.50 – \$2.00 | Very Low | Bottom of Home Screen, History Screen, and frequency-capped Settings Screen | Steady impression baseline without blocking navigation |
| **Native In-Feed Ad** | \$1.50 – \$4.00 | Low | Home Grid (between PDF and Image categories) | High engagement, blends into PureFile tile design |
| **Rewarded Video** | \$15.00 – \$35.00 | Positive / Opt-in | "Unlock higher file limit / HD DPI for this job" | High eCPM + Drives free users to sample Pro features |
| **Interstitial (Reserved)** | \$5.00 – \$15.00 | High | *Disabled in tool flow* to preserve flow; reserved for rare milestone opt-ins | High revenue per impression when used conservatively |

---

## 3. Screen-by-Screen Placement Blueprint

### 3.1. Onboarding Screen (`OnboardingScreen`)
* **Policy: 100% Ad-Free.**
* Tapping **"Get Started"** navigates immediately to the Home Screen with zero ads, zero interstitials, and zero delay. First impressions must convey quality and speed.

---

### 3.2. Home Screen (`HomeScreen`)

The Home Screen is the central hub where users search, select tools, and view Quick Access.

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
  * **Position:** Fixed at the bottom of the screen, elevated above the system navigation bar with proper `SafeArea`.
  * **Behavior:** Collapses completely if offline or when `isPro == true`.
* **Slot H2 — Native Tool-Styled Ad:**
  * **Format:** Custom Native Ad widget matching PureFile's `ToolCard` styling (16dp rounded corners, subtle border, theme-aware background).
  * **Position:** Displayed between the **PDF** category and **Image** category.

---

### 3.3. Tool Execution Flow (`ToolFlowScreen`)

The tool workflow has 5 distinct stages: `Pick` → `Ready` → `Running` → `Done` → `Failed`.

```
┌──────────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
│  1. Pick Stage   │ ──> │  2. Ready    │ ──> │  3. Running  │ ──> │  4. Done     │
│  (Drop Canvas)   │     │  (Options)   │     │ (Isolates)   │     │  (Result)    │
│  [INLINE BANNER] │     └──────────────┘     └──────────────┘     └──────────────┘
│  [Pick FilesBtn] │                                                      │
└──────────────────┘                                               [NO POPUP ADS]
         │                                                         [Direct Save]
  Dynamic Framing:
  • Free: 320x50 Ad
  • Pro: 0px / Full Canvas
```

#### Stage 1: Upload / Pick Stage (`_PickStage`) — **PERMANENT INLINE MONETIZATION FOR NON-PRO**
* **Permanent Policy for Non-Pro Users:**
  * Displays a clean, compact 320×50 inline banner framed right above the primary `FilledButton.icon(label: 'Pick files')`.
  * **Why This is Permanent:**
    1. **100% Guaranteed Viewability:** Every user must look at the action button to select files, maximizing AdMob impression viewability and eCPM.
    2. **Zero Misclicks & No Trapped Landing Pages:** A dedicated 16dp buffer prevents accidental taps, ensuring users are never thrown unexpectedly into advertiser web pages without an "X" button.
    3. **Google Policy Compliant:** Fully complies with Google’s Better Ads Standards by avoiding popups, intrusive overlays, or button overlap.
* **Pro User Experience (Zero Leftover Whitespace):**
  * When `isProProvider` evaluates to true, the ad banner widget and all surrounding `SizedBox` spacers are omitted from the widget tree.
  * The `Expanded` file drop canvas automatically claims 100% of the vertical space with **zero leftover blank space** or visual seams.
* **Implementation:**
  ```dart
  if (!isPro) ...[
    const SizedBox(height: 12),
    const AdBannerWidget(inline: true),
  ],
  const SizedBox(height: 16),
  FilledButton.icon(
    onPressed: () => _pickFiles(context, ref),
    icon: const Icon(Icons.file_open_rounded),
    label: Text(loc.pickFiles),
  ),
  ```

#### Stage 2: Options / Ready Stage (`_ReadyStage`)
* **Policy: Zero Clutter.**
* Keep options, sliders, and parameter fields completely unobstructed. No bottom banner to ensure comfortable keyboard inputs.

#### Stage 3: Running / Isolate Processing Stage (`_RunningStage`)
* **STRICT RULE — ZERO ADS ZONE:**
  * **No banners, no interstitials, no popups during active processing.**
  * File processing runs in background Dart isolates (CPU/memory intensive). Showing ads here causes UI stutter, isolate starvation, and damages user confidence in privacy.

#### Stage 4: Result / Done Stage (`_DoneStage`)
* **Policy: Frictionless Completion.**
* **No Interstitial Ads:** Users can immediately tap *"Save to Downloads"* or *"Share"* without being interrupted by full-screen video/static takeovers.
* Direct access to result files preserves user goodwill and prevents app store review complaints.

#### Stage 5: Error / Failed Stage (`_FailedStage`)
* **ZERO ADS ZONE:** If an operation fails, never show an ad.

---

### 3.4. Settings Screen (`SettingsScreen`)

* **Top Section:** Prominent **"PureFile Pro — Remove Ads Forever"** gradient card with feature highlights.
* **Bottom Section (Frequency-Capped Banner):**
  * **Free Users:** Displays only once every **3 visits** (`openCount % 3 == 0`), persisted across sessions via `SharedPreferences` (`pf_settings_open_count`).
  * **Pro Users:** 100% Ad-Free (banner parameter set to `null`, 0 height footprint).
  * **Implementation:**
    ```dart
    bottomNavigationBar: (!isPro && _showAd)
        ? const AdBannerWidget()
        : null,
    ```

---

### 3.5. History Screen (`HistoryScreen`)

* **Slot HI1 — Native In-Feed Card:**
  * Embedded directly in the ListView of processed jobs (between the 3rd and 4th entry).
* **Slot HI2 — Bottom Banner:**
  * Standard adaptive anchored banner at the bottom of the list (collapses for Pro).

---

### 3.6. Scanner & Sign Screens (`dev` branch)

* **Camera Viewfinder:** **100% Ad-Free.** Never show overlays on active camera viewfinders.
* **Signature Canvas:** **100% Ad-Free.** Drawing signatures requires fine touch precision; zero ads are rendered on the signing surface.
* **Review Screen:** Bottom banner while user reviews pages and selects filters.

---

### 3.7. Vault Screen (`VaultScreen`) — **SPECIAL TRUST EXEMPTION**

* **Policy: 100% Ad-Free Always.**
* The Private Vault holds encrypted, biometrically-secured personal files. Showing advertising networks inside an encrypted vault destroys the psychological feeling of absolute privacy and bank-grade isolation.
* Instead of external ads, place a subtle internal **"PureFile Pro Security"** badge.

---

## 4. Rewarded Video Strategy ("Pro Perks on Demand")

Rewarded ads create a **win-win exchange** where free users can temporarily unlock high-value capabilities without paying, while generating 10x-20x higher eCPMs:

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

### Key Rewarded Ad Opportunities:
1. **Large File Unlock:** Free limit is 50 MB. For files between 50 MB – 100 MB, offer: *"Watch a 15s video to process this file free"*.
2. **Ultra HD DPI in PDF-to-Image:** Free tier allows 1.0x & 2.0x DPI. Offer: *"Watch an ad to unlock 300 / 600 DPI Studio Quality for this export"*.
3. **Extra Signature Slot:** Free tier allows 1 saved signature. Offer: *"Watch an ad to save an additional signature"*.
4. **Batch Bonus:** Free tier allows 30 files in Merge PDF. Offer: *"Watch an ad to merge up to 50 files this time"*.

---

## 5. Technical Architecture & Implementation Summary

### 5.1. Directory Structure (`lib/core/ads/` & `lib/widgets/`)

```
lib/
├── core/
│   └── ads/
│       ├── ad_ids.dart            # Centralized unit IDs (Test vs Production toggle)
│       └── ad_service.dart        # Lifecycle, preloading, and safe initialization
└── widgets/
    ├── ad_banner_widget.dart      # Adaptive & Inline banner with Pro auto-collapse
    └── ad_native_card.dart        # PureFile-themed native card tile
```

### 5.2. Inline vs Anchored Banner Mode (`AdBannerWidget`)

The `AdBannerWidget` supports dual presentation modes to satisfy both pinned and inline requirements:

```dart
class AdBannerWidget extends ConsumerStatefulWidget {
  const AdBannerWidget({
    super.key,
    this.inline = false,
  });

  /// When true, renders a compact, centered inline banner without
  /// scaffold background and without bottom SafeArea.
  final bool inline;
  ...
}
```

* **When `inline == true`:** Renders a bounded, centered `SizedBox` (320×50 standard banner). Perfect for placement above buttons in `_PickStage`.
* **When `inline == false`:** Renders a full-width adaptive anchored banner with bottom `SafeArea`. Ideal for `HomeScreen` and `HistoryScreen`.
* **When `isPro == true` or offline:** Returns `const SizedBox.shrink()` with 0 height and 0 width, ensuring zero leftover space.

### 5.3. Immersive Mode & System Back Button Guardrail

To ensure users are never trapped in full-screen ad activities without an exit route:
* `ad.setImmersiveMode(false)` is explicitly configured in `AdService`.
* This guarantees the Android system navigation bar (hardware/gesture back buttons) and status bar remain visible and responsive at all times.

---

## 6. UX Guardrails & Compliance Checklist

1. **Zero Leftover Space for Pro:** Whenever an ad widget is hidden for Pro users, all accompanying `SizedBox` margins and divider padding must also be conditionally removed.
2. **Never on Back Pressed:** Never trigger full-screen ads when a user presses the back button to cancel or navigate back.
3. **Graceful Fallback:** If a rewarded ad fails to load (e.g., offline or network timeout), gracefully grant the user the single-use perk so they are never blocked from completing their file job.
4. **Volume Respect:** Ad audio must respect the device's silent/vibrate switch by default.
5. **No Deceptive Buttons:** Avoid vibrating banner ads or fake "Download" creatives that trick users into clicking.

---

## 7. Production AdMob Ad Units Checklist

When ready to switch from **Google Test Ads** to **Live Production AdMob Ads**, create the following ad units in the [Google AdMob Console](https://admob.google.com/):

### 7.1. AdMob App IDs (Required at App-Level)
* **Android App ID:** Format: `ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`
  * Added to `android/app/src/main/AndroidManifest.xml` under `<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="..."/>`
  * Added to `lib/core/ads/ad_ids.dart` in `_prodAndroidAppId`.
* **iOS App ID:** Format: `ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`
  * Added to `ios/Runner/Info.plist` under `<key>GADApplicationIdentifier</key><string>...</string>`
  * Added to `lib/core/ads/ad_ids.dart` in `_prodIosAppId`.

---

### 7.2. Production Ad Unit Mapping

| # | Ad Unit Format | AdMob Format Type | Screen Placement & Trigger | Suggested Ad Unit Name | Dart Mapping in `lib/core/ads/ad_ids.dart` |
| :-: | :--- | :--- | :--- | :--- | :--- |
| **1** | **Anchored Adaptive Banner** | **Banner** (Standard / Adaptive) | Pinned bottom navigation on Home, History, and Settings (1-in-3 cap) | `PureFile_Android_Banner`<br>`PureFile_iOS_Banner` | `_prodAndroidBannerId`<br>`_prodIosBannerId` |
| **2** | **Dynamic Inline Banner** | **Banner** (320x50 Standard) | Embedded directly above the *"Pick files"* button in Tool Flow (`_PickStage`) | `PureFile_Android_Inline_Banner`<br>`PureFile_iOS_Inline_Banner` | `_prodAndroidBannerId`<br>`_prodIosBannerId` |
| **3** | **Native In-Feed Ad** | **Native Advanced** | Grid tile card between PDF and Image tool categories on the Home Screen | `PureFile_Android_Native_Home`<br>`PureFile_iOS_Native_Home` | `_prodAndroidNativeId`<br>`_prodIosNativeId` |
| **4** | **Rewarded Video Ad** | **Rewarded** | Optional opt-in to temporarily unlock Pro limits (e.g., 100 MB large files or 300+ DPI PDF export) | `PureFile_Android_Rewarded_Perk`<br>`PureFile_iOS_Rewarded_Perk` | `_prodAndroidRewardedId`<br>`_prodIosRewardedId` |
| **5** | **App Open Ad** *(Optional)* | **App Open** | Cold app launch (max once every 4 hours, disabled for Pro) | `PureFile_Android_AppOpen`<br>`PureFile_iOS_AppOpen` | `_prodAndroidAppOpenId`<br>`_prodIosAppOpenId` |

---

### 7.3. Quick Switch Guide: Moving from Test to Production

All ad IDs are centralized in a single configuration file: [`lib/core/ads/ad_ids.dart`](file:///d:/buff_app/purefile/lib/core/ads/ad_ids.dart).

To transition to production:
1. Open `lib/core/ads/ad_ids.dart`.
2. Set `useTestAds = false`:
   ```dart
   static const bool useTestAds = false;
   ```
3. Paste the generated AdMob Unit IDs into the respective `_prod...` constants.
4. Replace the test Application ID in `android/app/src/main/AndroidManifest.xml` with your real AdMob Android App ID (`ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX`).
5. For iOS, replace the sample ID in `ios/Runner/Info.plist` with your real AdMob iOS App ID.
