# CI — Android APK builds

`.github/workflows/android.yml` builds a **single release APK** (arm64 for modern Android phones), so you can sideload and test directly.

## What it runs, in order

1. `flutter pub get` + `flutter gen-l10n`
2. `flutter analyze` — fails the build on any issue
3. `flutter test` — the test suite
4. `tool/egress_check.sh` — source-level network-egress scan
5. `flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols`
   - Produces a single release APK (`app-release.apk`)
   - Uses R8 code minification (`isMinifyEnabled = true`) & resource shrinking (`isShrinkResources = true`) with `android/app/proguard-rules.pro`
6. **Offline guarantee gate**: verifies the merged release manifest is INTERNET-free
7. Uploads release APK artifact: `purefile-release-apk` (`app-release.apk`)

## Getting the APK onto your phone

1. Open the repo on GitHub → **Actions** → latest *Android APK* run
2. Scroll to **Artifacts** → download `purefile-release-apk`
3. Unzip, copy `app-release.apk` to your phone, open it, and allow "install unknown
   apps" when prompted.

Artifacts are kept per-run; retention follows your repo's default (90 days).

## Signing note

The workflow machine has no `key.properties`/keystore (they're gitignored on
purpose), so Gradle falls back to **debug signing** — the build is still a
full release build (AOT, obfuscated-size, no INTERNET), just signed with the
debug key. Perfectly fine for local testing. Play Store uploads still use
the real keystore from a machine that has it (see `docs/store-listing.md`).

If you ever want CI to sign with the real key: store `key.properties` + the
keystore as base64 in repository secrets and decode them in a step before
the build — not enabled by default to keep secrets out of the repo.

## Also verify locally

```bash
flutter analyze && flutter test
bash tool/egress_check.sh
flutter build apk --release --target-platform android-arm64
```
