import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ads/ad_connectivity.dart';
import '../core/ads/ad_ids.dart';
import '../core/monetization/monetization_providers.dart';

/// Reactive, adaptive banner ad widget for PureFile.
///
/// Features:
/// 1. Zero-Footprint Pro Guarantee: When [isProProvider] is true, immediately
///    collapses to [SizedBox.shrink] and disposes any loaded ad.
/// 2. Graceful Fallback: If offline or loading fails, collapses seamlessly
///    without leaving blank spaces or broken layouts.
/// 3. Cross-Platform Safe: Disables cleanly in test or desktop environments.
class AdBannerWidget extends ConsumerStatefulWidget {
  const AdBannerWidget({
    super.key,
    this.adSize = AdSize.banner,
    this.inline = false,
  });

  final AdSize adSize;
  final bool inline;

  @override
  ConsumerState<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends ConsumerState<AdBannerWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;
  bool _hasFailed = false;
  bool _isInteractive = false;
  StreamSubscription<void>? _reconnectSub;

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _checkAndLoad();
    _listenToReconnection();
  }

  void _listenToReconnection() {
    _reconnectSub = AdConnectivity.instance.onReconnected.listen((_) {
      if (!mounted) return;
      final isPro = ref.read(isProProvider);
      if (isPro || !_isSupportedPlatform) return;

      if (_bannerAd == null || _hasFailed || !_isLoaded) {
        debugPrint('[AdBannerWidget] Network reconnected — auto-retrying banner load');
        setState(() {
          _hasFailed = false;
        });
        _loadAd();
      }
    });
  }

  void _checkAndLoad() {
    final isPro = ref.read(isProProvider);
    if (isPro || !_isSupportedPlatform) return;
    _loadAd();
  }

  void _loadAd() {
    if (_bannerAd != null || _hasFailed) return;

    _bannerAd = BannerAd(
      adUnitId: PfAdIds.banner,
      size: widget.adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (mounted) {
            setState(() {
              _isLoaded = true;
              _hasFailed = false;
            });
            // Delay interactivity by 1200ms to eliminate accidental clicks from route transitions
            Future<void>.delayed(const Duration(milliseconds: 1200), () {
              if (mounted) {
                setState(() => _isInteractive = true);
              }
            });
          }
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('[AdBannerWidget] Banner failed to load: ${err.message}');
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isLoaded = false;
              _hasFailed = true;
              _isInteractive = false;
            });
          }
        },
      ),
    );

    _bannerAd!.load();
  }

  @override
  void dispose() {
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _bannerAd?.dispose();
    _bannerAd = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reactively listen to Pro changes
    final isPro = ref.watch(isProProvider);

    if (isPro) {
      if (_bannerAd != null) {
        _bannerAd?.dispose();
        _bannerAd = null;
      }
      return const SizedBox.shrink();
    }

    if (!_isSupportedPlatform || !_isLoaded || _bannerAd == null) {
      return const SizedBox.shrink();
    }

    if (widget.inline) {
      return Center(
        child: SizedBox(
          width: _bannerAd!.size.width.toDouble(),
          height: _bannerAd!.size.height.toDouble(),
          child: IgnorePointer(
            ignoring: !_isInteractive,
            child: AdWidget(ad: _bannerAd!),
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      bottom: true,
      child: Container(
        width: double.infinity,
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Center(
          child: SizedBox(
            width: _bannerAd!.size.width.toDouble(),
            height: _bannerAd!.size.height.toDouble(),
            child: IgnorePointer(
              ignoring: !_isInteractive,
              child: AdWidget(ad: _bannerAd!),
            ),
          ),
        ),
      ),
    );
  }
}
