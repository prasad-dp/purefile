import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'billing_service.dart';

/// App-wide BillingService singleton provider.
final billingServiceProvider = Provider<BillingService>((ref) {
  final service = BillingService();
  ref.onDispose(service.dispose);
  return service;
});

/// Pro entitlement state notifier.
class ProNotifier extends StateNotifier<bool> {
  ProNotifier(this._billingService) : super(_billingService.isPro) {
    _sub = _billingService.proStatusStream.listen((status) {
      if (mounted) {
        state = status;
      }
    });
  }

  final BillingService _billingService;
  StreamSubscription<bool>? _sub;

  Future<void> toggleForTesting() async {
    final next = !state;
    await _billingService.setProStatus(next);
    state = next;
  }

  Future<void> setPro(bool isPro) async {
    await _billingService.setProStatus(isPro);
    state = isPro;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _sub = null;
    super.dispose();
  }
}

/// Reactive provider tracking whether the current user is PureFile Pro.
final isProProvider = StateNotifierProvider<ProNotifier, bool>((ref) {
  final billing = ref.watch(billingServiceProvider);
  return ProNotifier(billing);
});

/// Temporary one-job Pro limits pass earned by opting into a Rewarded Video Ad.
/// Consumed automatically when the next tool job finishes. Does NOT alter paid
/// Pro status or disable passive ads permanently.
final rewardedProPassProvider = StateProvider<bool>((ref) => false);

/// Effective Pro limits entitlement: true for paid Pro users OR when a
/// one-job rewarded pass is active (unlocks 500 MB files, 100-file batches,
/// 1 GB ZIP extraction, and Ultra HD 600 DPI).
final hasProLimitsProvider = Provider<bool>((ref) {
  return ref.watch(isProProvider) || ref.watch(rewardedProPassProvider);
});
