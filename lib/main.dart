import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/ads/ad_service.dart';
import 'core/monetization/billing_service.dart';
import 'core/monetization/monetization_providers.dart';
import 'core/privacy/crash_log_store.dart';
import 'core/share_intake/share_intake.dart';

/// Global crash safety net (docs/architecture.md — reliability rules):
/// everything lands in a capped local ring buffer (F15 CrashLogStore),
/// is surfaced in Settings → Privacy dashboard → Crash log, and the app
/// never white-screens. F15: one shared store for writers and readers.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final crashLog = CrashLogStore();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    crashLog.append('flutter', details.exceptionAsString());
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    crashLog.append('platform', error.toString());
    return true;
  };

  // Pre-read cached Pro entitlement before Frame 1 so Pro users never trigger
  // AdMob initialization or banner/native ad requests during startup.
  SharedPreferences? prefs;
  try {
    prefs = await SharedPreferences.getInstance();
  } catch (_) {}
  final cachedIsPro = prefs?.getBool(BillingService.prefKeyIsPro) ?? false;
  AdService.instance.setProStatus(cachedIsPro);

  // ProviderScope is REQUIRED for every ref-based screen (was missing — a
  // latent crash on device, masked by tests that never pumped ref screens).
  // F16: the share-intake controller starts listening here, app-level.
  runApp(
    ProviderScope(
      overrides: [
        if (prefs != null)
          billingServiceProvider.overrideWith((ref) {
            final service = BillingService(prefs: prefs);
            ref.onDispose(service.dispose);
            return service;
          }),
      ],
      child: _ShareIntakeBoot(child: const PureFileApp()),
    ),
  );
}

class _ShareIntakeBoot extends ConsumerStatefulWidget {
  const _ShareIntakeBoot({required this.child});

  final Widget child;

  @override
  ConsumerState<_ShareIntakeBoot> createState() => _ShareIntakeBootState();
}

class _ShareIntakeBootState extends ConsumerState<_ShareIntakeBoot> {
  @override
  void initState() {
    super.initState();
    // Registers the cold-start pull + warm-share stream once for the app.
    ref.read(shareIntakeProvider.notifier).start();
    _initMonetization();
  }

  Future<void> _initMonetization() async {
    final billing = ref.read(billingServiceProvider);
    try {
      await billing.initialize();
    } catch (e) {
      debugPrint('[Boot] Billing initialization error: $e');
    }
    // Initialize Google Mobile Ads with known Pro status so Pro users
    // never preload background ads on startup.
    await AdService.instance.initialize(isPro: billing.isPro);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(isProProvider, (_, isPro) {
      AdService.instance.setProStatus(isPro);
    });
    return widget.child;
  }
}
