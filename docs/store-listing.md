# PureFile — Store listing copy (F17)

All copy below is factual to the shipped app: **all file processing runs 100%
on-device** (never uploaded), while `INTERNET` is used solely by Google AdMob
(free tier), Google Play Billing (optional Pro upgrade), and Google Play In-App
Review. Machine-readable Play Store files also live under
`fastlane/metadata/android/` and are synced automatically by
`.github/workflows/play-store-publish.yml`.

---

## App name (max 30 chars)
PureFile: Offline PDF & Tools

## Short description (max 80 chars)
Private PDF, image & ZIP tools processed 100% on-device. Your files stay local.

## Full description
PureFile is a private, fast, on-device file toolbox for PDFs, images, ZIP
archives, document scanning, OCR, PDF signing, and an AES-256 encrypted vault.
Every file you process stays on your phone—never uploaded to any server.

**100% on-device file processing**
Your PDFs, photos, scans, signatures, and vault files are processed locally on
your device. Every tool works completely offline, even in airplane mode—with no
account or sign-in required.

**All 12 tools included**
- Compress PDF — shrink large PDFs without making files bigger than the original
- Merge PDF — combine multiple PDFs in any drag-and-drop order
- Split PDF — split by page intervals, custom page ranges, or selected pages
- Images → PDF — JPG/PNG/WebP/HEIC to a single PDF (A4 or fit-to-image)
- PDF → Images — render pages as PNG or JPG (up to 300 DPI free, 600 DPI Pro)
- Compress Images — batch-compress photos with quality presets and downscale
- Convert Image — batch-convert between JPG, PNG, and WebP
- Create ZIP / Extract ZIP — with zip-slip and zip-bomb protection
- Document Scanner — camera capture, edge detect, perspective fix, clean PDF
- Offline OCR — searchable PDFs with bundled on-device models (Latin, CJK, Devanagari)
- Sign & Stamp PDF — draw once, place anywhere, flattened into the page
- Private Vault — AES-256-GCM encryption, biometric unlock, auto-lock

**Free with optional PureFile Pro upgrade**
PureFile is free with non-intrusive ads (which collapse cleanly offline).
Upgrade anytime to PureFile Pro via Google Play to remove all ads and unlock
500 MB files, 100-file batches, 600 DPI exports, and 1 GB archive extraction.

## What's new (first release)
First public release of PureFile!
• 12 on-device PDF, image, ZIP, OCR, document scanning & PDF signing tools
• AES-256-GCM encrypted Private Vault with biometric unlock and auto-lock
• Works completely offline — your files are never uploaded
• Optional PureFile Pro upgrade removes ads and unlocks 500 MB files, 100-file batches, 600 DPI exports, and 1 GB archive extraction

## Keywords
pdf compress, merge pdf, split pdf, image converter, zip, document scanner,
ocr, sign pdf, private vault, offline tools, file manager, privacy

## Privacy policy (hostable HTML in `docs/privacy-policy.html`)
PureFile processes all files (PDFs, images, ZIPs, scans, OCR, signatures, and Private Vault items) 100% locally on your device — your files are never uploaded to any server. Free users see Google AdMob ads, and optional upgrades are processed through Google Play Billing; upgrading to PureFile Pro removes all ads completely. Crash logs and 7-day output history stay local on your device and can be cleared anytime from Settings.

## Data safety form (Play Store)
- **User files / documents / photos:** Not collected or shared — processed 100% on-device.
- **Google AdMob SDK (free tier):** Declare **Device or other IDs** (Advertising ID), **App interactions**, and **Diagnostics** as collected/shared by third-party advertising SDK (Google Mobile Ads), encrypted in transit.
- **Google Play Billing (Pro upgrade):** Declare **Purchase history** (handled by Google Play).
- **Privacy Policy URL:** Required by Play Console whenever AdMob / Advertising ID is declared — enable GitHub Pages on `docs/` and link `privacy-policy.html`.

## Automated publishing via GitHub Actions (`.github/workflows/play-store-publish.yml`)
1. Add repository secret `PLAY_STORE_SERVICE_ACCOUNT_JSON` (your Google Play Developer API service account JSON key with Release Manager permission).
2. Ensure your signed bundle is committed or placed at `output/release/*.aab` (and optional `output/release/mapping.txt`).
3. Run **Actions → Publish to Google Play → Run workflow**:
   - Verifies the `.aab` has a valid non-debug release signature (`jarsigner -verify`).
   - Validates Play Store metadata character limits.
   - Uploads the `.aab`, R8 `mapping.txt` (if present), and release notes (`fastlane/metadata/android/whatsnew/whatsnew-en-US`) to the chosen Play Console track (`internal`, `alpha`, `beta`, or `production`).
   - Optionally syncs store listing text (`title`, `short_description`, `full_description`) via Fastlane Supply when `sync_metadata` is checked.
4. **Google Play API note:** The very first `.aab` for a brand-new app must be uploaded once manually in Play Console to initialize the app; every subsequent release works end-to-end via the workflow.

