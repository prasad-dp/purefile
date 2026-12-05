import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ads/ad_connectivity.dart';
import '../core/ads/ad_ids.dart';
import '../core/ads/ad_service.dart';
import '../core/monetization/monetization_providers.dart';

/// Reactive, adaptive banner ad widget for PureFile.
///
/// Features:
/// 1. Zero-Footprint Dynamic Collapse: When [isProProvider] is true, offline,
///    still loading, failed, or on a screen too small to fit the ad unclipped,
///    collapses smoothly to 0×0 (`SizedBox.shrink`) including its [margin] so
///    surrounding layouts dynamically reclaim 100% of the space.
/// 2. Compact & Width-Safe Inline Mode: For `inline: true`, uses the compact
///    320×50 standard banner when container width >= 320dp and falls back to an
///    anchored adaptive width for narrower viewports (< 320dp), never overflowing
///    or clipping.
/// 3. SDK-Init & Retry Safe: Waits for [AdService.ensureInitialized] and retries
///    transient failures with bounded backoff plus network-reconnection reload.
class AdBannerWidget extends ConsumerStatefulWidget {
  const AdBannerWidget({
    super.key,
    this.adSize = AdSize.banner,
    this.inline = false,
    this.margin,
  });

  final AdSize adSize;
  final bool inline;

  /// Optional outer margin applied ONLY when the ad is actually loaded and
  /// visible, preventing orphan whitespace when the banner collapses.
  final EdgeInsetsGeometry? margin;

  @override
  ConsumerState<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends ConsumerState<AdBannerWidget> {
  BannerAd? _bannerAd;
  AdSize? _resolvedSize;
  bool _isLoading = false;
  bool _isLoaded = false;
  bool _hasFailed = false;
  bool _isInteractive = false;
  int _lastMeasuredWidth = 0;
  int _loadedForWidth = 0;
  int _retryAttempt = 0;
  bool _frameActionScheduled = false;
  Timer? _retryTimer;
  Timer? _interactiveTimer;
  StreamSubscription<void>? _reconnectSub;

  static const int _maxRetries = 2;
  static const List<Duration> _retryDelays = [
    Duration(seconds: 15),
    Duration(seconds: 45),
  ];

  /// Minimum viewport height to show an inline banner without cramping the screen.
  static const double _minInlineViewportHeight = 420;

  /// Width delta (dp) that triggers an adaptive banner reload (e.g. rotation / split-screen).
  static const int _widthReloadThresholdDp = 24;

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _listenToReconnection();
  }

  void _listenToReconnection() {
    _reconnectSub = AdConnectivity.instance.onReconnected.listen((_) {
      if (!mounted) return;
      final isPro = ref.read(isProProvider);
      if (isPro || !_isSupportedPlatform) return;

      if (_bannerAd == null || _hasFailed || !_isLoaded) {
        debugPrint(
          '[AdBannerWidget] Network reconnected — auto-retrying banner load',
        );
        _retryTimer?.cancel();
        _retryAttempt = 0;
        if (mounted) {
          setState(() => _hasFailed = false);
        }
        if (_lastMeasuredWidth > 0) {
          _loadAd(_lastMeasuredWidth);
        }
      }
    });
  }

  void _checkAndLoad(int availableWidth) {
    final isPro = ref.read(isProProvider);
    if (isPro || !_isSupportedPlatform || availableWidth <= 0) return;
    if (!AdConnectivity.instance.isConnected) return;
    _loadAd(availableWidth);
  }

  Future<void> _loadAd(int availableWidth) async {
    if (!mounted || _isLoading || _bannerAd != null) return;
    if (!AdConnectivity.instance.isConnected) return;
    final unitId = PfAdIds.banner;
    if (!PfAdIds.isConfigured(unitId)) return;

    _isLoading = true;
    try {
      final ready = await AdService.instance.ensureInitialized();
      if (!ready ||
          !mounted ||
          ref.read(isProProvider) ||
          !AdConnectivity.instance.isConnected) {
        _isLoading = false;
        return;
      }

      AdSize size = widget.adSize;
      if (widget.adSize == AdSize.banner) {
        if (widget.inline) {
          // Keep inline banner compact (320x50) when it fits, or adapt down on
          // narrow screens (< 320dp, e.g. compact phones or split-screen) so
          // the ad never overflows or gets clipped.
          if (availableWidth < AdSize.banner.width) {
            final adaptive =
                await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
              availableWidth,
            );
            if (adaptive != null && adaptive.width <= availableWidth) {
              size = adaptive;
            } else {
              _isLoading = false;
              return;
            }
          }
        } else {
          final adaptive =
              await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
            availableWidth,
          );
          if (adaptive != null && adaptive.width <= availableWidth) {
            size = adaptive;
          } else if (availableWidth >= AdSize.banner.width) {
            size = AdSize.banner;
          } else {
            _isLoading = false;
            return;
          }
        }
      }

      if (!mounted || ref.read(isProProvider)) {
        _isLoading = false;
        return;
      }

      _resolvedSize = size;
      _loadedForWidth = availableWidth;
      final banner = BannerAd(
        adUnitId: unitId,
        size: size,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            _isLoading = false;
            _retryAttempt = 0;
            if (!mounted || ref.read(isProProvider)) {
              ad.dispose();
              if (identical(_bannerAd, ad)) _bannerAd = null;
              return;
            }
            setState(() {
              _isLoaded = true;
              _hasFailed = false;
              _isInteractive = false;
            });
            // Delay interactivity by 1200ms to eliminate accidental clicks during transitions.
            _interactiveTimer?.cancel();
            _interactiveTimer = Timer(const Duration(milliseconds: 1200), () {
              if (mounted && identical(_bannerAd, ad)) {
                setState(() => _isInteractive = true);
              }
            });
          },
          onAdFailedToLoad: (ad, err) {
            debugPrint('[AdBannerWidget] Banner failed to load: ${err.message}');
            ad.dispose();
            _isLoading = false;
            if (mounted) {
              setState(() {
                if (identical(_bannerAd, ad)) _bannerAd = null;
                _resolvedSize = null;
                _loadedForWidth = 0;
                _isLoaded = false;
                _hasFailed = true;
                _isInteractive = false;
              });
              _scheduleRetry();
            }
          },
        ),
      );

      _bannerAd = banner;
      await banner.load();
    } catch (e) {
      debugPrint('[AdBannerWidget] Banner load exception: $e');
      _isLoading = false;
      if (mounted) {
        _scheduleRetry();
      }
    }
  }

  void _scheduleRetry() {
    if (!mounted ||
        ref.read(isProProvider) ||
        _retryAttempt >= _maxRetries ||
        !AdConnectivity.instance.isConnected) {
      return;
    }
    final delay = _retryDelays[_retryAttempt];
    _retryAttempt++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (!mounted || ref.read(isProProvider)) return;
      if (_bannerAd == null && !_isLoading && _lastMeasuredWidth > 0) {
        setState(() => _hasFailed = false);
        _loadAd(_lastMeasuredWidth);
      }
    });
  }

  void _disposeActiveAd() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _interactiveTimer?.cancel();
    _interactiveTimer = null;
    _bannerAd?.dispose();
    _bannerAd = null;
    _resolvedSize = null;
    _loadedForWidth = 0;
    _isLoading = false;
    _isLoaded = false;
    _isInteractive = false;
  }

  @override
  void dispose() {
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _disposeActiveAd();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reactively tear down any active ad when the user upgrades to Pro.
    ref.listen<bool>(isProProvider, (_, isPro) {
      if (isPro) {
        _disposeActiveAd();
      }
    });

    final isPro = ref.watch(isProProvider);
    if (isPro) {
      return const SizedBox.shrink();
    }

    final viewportHeight = MediaQuery.sizeOf(context).height;
    final inlineCramped =
        widget.inline && viewportHeight < _minInlineViewportHeight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final availableWidth = rawWidth.isFinite ? rawWidth.floor() : 0;
        if (availableWidth > 0) {
          _lastMeasuredWidth = availableWidth;
        }

        final size = _resolvedSize ?? _bannerAd?.size;
        final fitsWidth =
            size != null && (availableWidth <= 0 || size.width <= availableWidth);

        // Reload bottom adaptive banner when orientation / split-screen changes width significantly,
        // or when a narrow inline banner (<320dp) widens back to fit the standard 320x50 banner.
        final needsInlineWiden = widget.inline &&
            _isSupportedPlatform &&
            _bannerAd != null &&
            !_isLoading &&
            size != null &&
            size.width < AdSize.banner.width &&
            availableWidth >= AdSize.banner.width;

        final needsWidthReload = needsInlineWiden ||
            (!widget.inline &&
                _isSupportedPlatform &&
                _bannerAd != null &&
                !_isLoading &&
                availableWidth > 0 &&
                _loadedForWidth > 0 &&
                (availableWidth - _loadedForWidth).abs() >
                    _widthReloadThresholdDp);

        // Release platform view cleanly when layout becomes too cramped or narrow to fit.
        final needsLayoutDispose = _bannerAd != null &&
            !_isLoading &&
            (inlineCramped || !fitsWidth);

        if ((needsWidthReload || needsLayoutDispose) && !_frameActionScheduled) {
          _frameActionScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameActionScheduled = false;
            if (!mounted) return;
            _disposeActiveAd();
            setState(() => _hasFailed = false);
            if (!inlineCramped && availableWidth > 0) {
              _checkAndLoad(availableWidth);
            }
          });
        } else if (_isSupportedPlatform &&
            !inlineCramped &&
            availableWidth > 0 &&
            _bannerAd == null &&
            !_isLoading &&
            !_hasFailed &&
            !_frameActionScheduled) {
          _frameActionScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameActionScheduled = false;
            if (mounted) _checkAndLoad(availableWidth);
          });
        }

        final visible = _isSupportedPlatform &&
            !inlineCramped &&
            _isLoaded &&
            _bannerAd != null &&
            fitsWidth &&
            !needsWidthReload;

        Widget child;
        if (!visible) {
          child = const SizedBox.shrink();
        } else {
          final adBox = SizedBox(
            width: size.width.toDouble(),
            height: size.height.toDouble(),
            child: IgnorePointer(
              ignoring: !_isInteractive,
              child: AdWidget(ad: _bannerAd!),
            ),
          );

          if (widget.inline) {
            child = Padding(
              padding: widget.margin ?? EdgeInsets.zero,
              child: Center(child: adBox),
            );
          } else {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            child = SafeArea(
              top: false,
              bottom: true,
              child: Container(
                width: double.infinity,
                margin: widget.margin,
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Center(child: adBox),
              ),
            );
          }
        }

        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.bottomCenter,
          child: child,
        );
      },
    );
  }
}
