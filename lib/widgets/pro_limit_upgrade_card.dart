import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/ads/ad_connectivity.dart';
import '../core/ads/ad_service.dart';
import '../core/monetization/monetization_providers.dart';
import '../core/theme.dart' show PfHaptics;

/// Callback signature for invoking a rewarded ad flow (injectable for tests).
typedef RewardedAdRunner = void Function({
  required bool isPro,
  required VoidCallback onEarned,
  required VoidCallback onDismissed,
  required VoidCallback onFailedToLoad,
});

/// Contextual upgrade card shown ONLY when a free user hits a real Pro limit
/// (>50 MB file, >30 files, >100 MB batch, >200 MB archive, or >300 DPI).
///
/// Provides:
/// 1. Direct "Unlock with Pro" CTA linking to `/pro`.
/// 2. Optional "Watch 1 ad for this job" Rewarded Video button that grants a
///    one-job Pro pass — automatically collapsing to 0px when offline, Pro, or
///    on unsupported platforms so offline UX stays completely clean.
class ProLimitUpgradeCard extends ConsumerStatefulWidget {
  const ProLimitUpgradeCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onUnlocked,
    this.compact = false,
    this.rewardedLabel = 'Watch 1 ad for this job',
    this.allowRewardedOverride,
    this.rewardedAdRunner,
  });

  final String title;
  final String subtitle;

  /// Invoked after the user either upgrades to Pro or earns a 1-job rewarded pass.
  final VoidCallback onUnlocked;

  /// Uses tighter padding/spacing for inline placement (e.g. inside Ready or DPI card).
  final bool compact;

  /// Label for the optional rewarded ad button.
  final String rewardedLabel;

  /// Optional test override controlling whether the rewarded button is offered.
  @visibleForTesting
  final bool? allowRewardedOverride;

  /// Optional test override for presenting a rewarded ad.
  @visibleForTesting
  final RewardedAdRunner? rewardedAdRunner;

  @override
  ConsumerState<ProLimitUpgradeCard> createState() =>
      _ProLimitUpgradeCardState();
}

class _ProLimitUpgradeCardState extends ConsumerState<ProLimitUpgradeCard> {
  static const Color _gold = Color(0xFFF59E0B);
  static const Color _goldDark = Color(0xFFD97706);

  bool _loadingRewarded = false;

  Future<void> _openProPaywall() async {
    PfHaptics.tap();
    await context.push('/pro');
    if (!mounted) return;
    if (ref.read(isProProvider)) {
      widget.onUnlocked();
    }
  }

  void _watchRewardedAd() {
    if (_loadingRewarded) return;
    PfHaptics.tap();
    setState(() => _loadingRewarded = true);

    void onEarned() {
      if (!mounted) return;
      ref.read(rewardedProPassProvider.notifier).state = true;
      setState(() => _loadingRewarded = false);
      PfHaptics.success();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('1-job Pro pass unlocked!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      widget.onUnlocked();
    }

    void onDismissed() {
      if (!mounted) return;
      setState(() => _loadingRewarded = false);
    }

    void onFailedToLoad() {
      if (!mounted) return;
      setState(() => _loadingRewarded = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No ad available right now. You can unlock anytime with Pro.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    final runner = widget.rewardedAdRunner;
    if (runner != null) {
      runner(
        isPro: ref.read(isProProvider),
        onEarned: onEarned,
        onDismissed: onDismissed,
        onFailedToLoad: onFailedToLoad,
      );
      return;
    }

    AdService.instance.showRewardedAd(
      isPro: ref.read(isProProvider),
      onEarnedReward: (_) => onEarned(),
      onDismissed: onDismissed,
      onFailedToLoad: onFailedToLoad,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasProLimits = ref.watch(hasProLimitsProvider);
    if (hasProLimits) {
      return const SizedBox.shrink();
    }

    final isOnline = ref.watch(isOnlineProvider).valueOrNull ??
        AdConnectivity.instance.isConnected;
    final canShowRewarded = widget.allowRewardedOverride ??
        (isOnline && AdService.instance.canOfferRewardedAd);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final padding = widget.compact
        ? const EdgeInsets.all(12)
        : const EdgeInsets.all(16);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _gold.withValues(alpha: isDark ? 0.14 : 0.10),
            _goldDark.withValues(alpha: isDark ? 0.05 : 0.03),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _gold.withValues(alpha: 0.40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: widget.compact ? 32 : 38,
                height: widget.compact ? 32 : 38,
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.workspace_premium_rounded,
                  color: isDark ? _gold : _goldDark,
                  size: widget.compact ? 18 : 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: (widget.compact
                              ? theme.textTheme.titleSmall
                              : theme.textTheme.titleMedium)
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: widget.compact ? 10 : 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: const Color(0xFF111827),
              padding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: widget.compact ? 10 : 12,
              ),
            ),
            onPressed: _openProPaywall,
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: const Text(
              'Unlock with Pro',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: !canShowRewarded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: _gold.withValues(alpha: 0.5)),
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: widget.compact ? 9 : 11,
                        ),
                      ),
                      onPressed: _loadingRewarded ? null : _watchRewardedAd,
                      icon: _loadingRewarded
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.play_circle_outline_rounded,
                              size: 18),
                      label: Text(
                        _loadingRewarded
                            ? 'Loading ad...'
                            : widget.rewardedLabel,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
