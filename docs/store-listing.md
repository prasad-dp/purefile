# PureFile — Store listing copy (F17)

All copy is factual to the shipped app. The privacy claims below are enforced
by the manifest: **no `android.permission.INTERNET`**, so the OS itself blocks
any network access.

---

## App name
PureFile — Offline File Toolbox

## Tagline (30 chars)
Your files never leave your phone.

## Short description (80 chars)
PDF, image & ZIP tools that run 100% on your device. No uploads. Ever.

## Full description

PureFile is a private, fully offline file toolbox. Compress, merge, split and
convert PDFs, batch-edit images, pack and unpack ZIPs, scan documents with
your camera, OCR text, sign PDFs, and keep sensitive files in an encrypted
vault — all without an account, without ads, and without internet access.

**Zero uploads, provably.** PureFile does not request the INTERNET permission.
Android blocks all network access at the OS level. Airplane mode is the full
feature set.

**Tools included**
- Compress PDF — smaller files, never worse than the original
- Merge PDF — combine PDFs and images in any order
- Split PDF — ranges, extract pages, every-N
- Images → PDF — JPG/PNG/WebP/HEIC to a single PDF
- PDF → Images — render pages as JPG or PNG
- Compress Images — batch, quality presets, optional downscale
- Convert Image — JPG ↔ PNG ↔ WebP
- Create ZIP / Extract ZIP — with zip-slip and zip-bomb protection
- Document Scanner — camera capture, edge detect, perspective fix, clean PDF
- OCR — searchable PDFs with bundled on-device models (Latin, CJK, Devanagari)
- Sign & Stamp — draw once, place anywhere, flattened into the page
- Private Vault — AES-256-GCM encryption, biometric unlock, auto-lock
- History — your last 7 days of outputs, stored only on this device

**Why private by design**
- No internet permission — uploads are impossible, not just promised
- No accounts, no analytics, no ads, no tracking SDKs
- Everything runs on-device, in airplane mode
- Vault files are AES-256-GCM encrypted; forgotten vault secret = data stays
  unreadable (by design — stated up front)

**Free and open by simplicity.** No subscriptions. No watermark.

## What's new (first release)
First public release: 12 tools, encrypted vault, document scanner, OCR with
bundled offline models, and a privacy dashboard that shows exactly what the
app stored — and that it uploaded nothing.

## Keywords
pdf compress, merge pdf, split pdf, image converter, zip, document scanner,
ocr, sign pdf, private vault, offline tools, file manager, privacy

## Privacy policy (short-form)
PureFile processes all files (PDFs, images, ZIPs, scans, OCR, signatures, and Private Vault items) 100% locally on your device — your files are never uploaded to any server. Free users see Google AdMob ads, and optional upgrades are processed through Google Play Billing; upgrading to PureFile Pro removes all ads completely. Crash logs and 7-day output history stay local on your device and can be cleared anytime from Settings.

## Data safety form (Play Store)
- **User files / documents / photos:** Not collected or shared — processed 100% on-device.
- **Google AdMob SDK (free tier):** Declare **Device or other IDs** (Advertising ID), **App interactions**, and **Diagnostics** as collected/shared by third-party advertising SDK (Google Mobile Ads), encrypted in transit.
- **Google Play Billing (Pro upgrade):** Declare **Purchase history** (handled by Google Play).
- **Privacy Policy URL:** Required by Play Console whenever AdMob / Advertising ID is declared — host the privacy policy on a public HTTPS URL and link it in Play Console.

## Notes for the release engineer
- Version: keep `version` in `pubspec.yaml` in sync with `aboutBody` in `lib/l10n/app_en.arb`.
- Signing: `android/key.properties` + `android/app/pf-release.keystore` are gitignored. **Losing the keystore loses the ability to update the listing — back it up securely.**
- Play Store Release Build (AAB + R8 + Dart obfuscation + symbols):
  `flutter build appbundle --release --obfuscate --split-debug-info=build/app/outputs/symbols`
  Upload `build/app/outputs/bundle/release/app-release.aab` to Play Console, and archive `build/app/outputs/symbols/` + `build/app/outputs/mapping/release/mapping.txt` for crash deobfuscation.
- Play Console Advertising ID declaration: mark **Yes** (used by Google Mobile Ads SDK for advertising/marketing).
- Checklist before tagging a release: see the hardening matrix (F18) in `docs/plan.md`.
