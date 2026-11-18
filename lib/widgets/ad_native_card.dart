import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ads/ad_connectivity.dart';
import '../core/ads/ad_ids.dart';
import '../core/monetization/monetization_providers.dart';

/// Native-styled ad card designed to blend into PureFile's category grid.
class AdNativeCard extends ConsumerStatefulWidget {
  const AdNativeCard({super.key});

  @override
  ConsumerState<AdNativeCard> createState() => _AdNativeCardState();
}

class _AdNativeCardState extends ConsumerState<AdNativeCard> {
  NativeAd? _nativeAd;
  bool _isLoaded = false;
  bool _hasFailed = false;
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

      if (_nativeAd == null || _hasFailed || !_isLoaded) {
        debugPrint('[AdNativeCard] Network reconnected — auto-retrying native ad load');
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
    if (_nativeAd != null || _hasFailed) return;

    _nativeAd = NativeAd(
      adUnitId: PfAdIds.native,
      factoryId: 'purefileNativeAdFactory',
      request: const AdRequest(),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          if (mounted) {
            setState(() {
              _isLoaded = true;
              _hasFailed = false;
            });
          }
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('[AdNativeCard] Native ad failed to load: ${err.message}');
          ad.dispose();
          if (mounted) {
            setState(() {
              _nativeAd = null;
              _isLoaded = false;
              _hasFailed = true;
            });
          }
        },
      ),
    );

    _nativeAd!.load();
  }

  @override
  void dispose() {
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _nativeAd?.dispose();
    _nativeAd = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPro = ref.watch(isProProvider);
    if (isPro) {
      if (_nativeAd != null) {
        _nativeAd?.dispose();
        _nativeAd = null;
      }
      return const SizedBox.shrink();
    }

    if (!_isSupportedPlatform || !_isLoaded || _nativeAd == null) {
      return const SizedBox.shrink();
    }

    return Container(
      height: 90,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: AdWidget(ad: _nativeAd!),
    );
  }
}
