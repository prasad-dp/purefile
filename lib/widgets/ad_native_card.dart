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
import '../core/theme.dart';

/// Native-styled ad card designed to blend into PureFile's category grid.
///
/// Uses Google Mobile Ads' built-in [NativeTemplateStyle] (`TemplateType.small`)
/// so native ads render reliably on both Android and iOS without requiring
/// custom native factory registrations, while matching PureFile's light/dark theme.
class AdNativeCard extends ConsumerStatefulWidget {
  const AdNativeCard({super.key});

  @override
  ConsumerState<AdNativeCard> createState() => _AdNativeCardState();
}

class _AdNativeCardState extends ConsumerState<AdNativeCard> {
  NativeAd? _nativeAd;
  Brightness? _loadedBrightness;
  bool _isLoading = false;
  bool _isLoaded = false;
  bool _hasFailed = false;
  bool _isInteractive = false;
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

  /// Minimum width (dp) required to display AdMob's small native template unclipped.
  static const double _minNativeWidth = 260;

  /// Cap card width on tablets/foldables so the native layout remains balanced.
  static const double _maxNativeWidth = 560;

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

      if (_nativeAd == null || _hasFailed || !_isLoaded) {
        debugPrint(
          '[AdNativeCard] Network reconnected — auto-retrying native ad load',
        );
        _retryTimer?.cancel();
        _retryAttempt = 0;
        if (mounted) {
          setState(() => _hasFailed = false);
        }
        _loadAd();
      }
    });
  }

  void _checkAndLoad() {
    final isPro = ref.read(isProProvider);
    if (isPro || !_isSupportedPlatform) return;
    if (!AdConnectivity.instance.isConnected) return;
    _loadAd();
  }

  NativeTemplateStyle _buildTemplateStyle() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final accent = isDark ? PfColors.primaryDark : PfColors.primaryLight;
    final bgColor = theme.cardColor;

    return NativeTemplateStyle(
      templateType: TemplateType.small,
      mainBackgroundColor: bgColor,
      cornerRadius: 12.0,
      callToActionTextStyle: NativeTemplateTextStyle(
        textColor: Colors.white,
        backgroundColor: accent,
        style: NativeTemplateFontStyle.bold,
        size: 13.0,
      ),
      primaryTextStyle: NativeTemplateTextStyle(
        textColor: scheme.onSurface,
        backgroundColor: bgColor,
        style: NativeTemplateFontStyle.bold,
        size: 14.0,
      ),
      secondaryTextStyle: NativeTemplateTextStyle(
        textColor: scheme.onSurfaceVariant,
        backgroundColor: bgColor,
        style: NativeTemplateFontStyle.normal,
        size: 12.0,
      ),
      tertiaryTextStyle: NativeTemplateTextStyle(
        textColor: scheme.onSurfaceVariant,
        backgroundColor: bgColor,
        style: NativeTemplateFontStyle.normal,
        size: 11.0,
      ),
    );
  }

  Future<void> _loadAd() async {
    if (!mounted || _isLoading || _nativeAd != null) return;
    if (!AdConnectivity.instance.isConnected) return;
    final unitId = PfAdIds.native;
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

      final brightness = Theme.of(context).brightness;
      final templateStyle = _buildTemplateStyle();
      final nativeAd = NativeAd(
        adUnitId: unitId,
        request: const AdRequest(),
        nativeTemplateStyle: templateStyle,
        listener: NativeAdListener(
          onAdLoaded: (ad) {
            _isLoading = false;
            _retryAttempt = 0;
            if (!mounted || ref.read(isProProvider)) {
              ad.dispose();
              if (identical(_nativeAd, ad)) _nativeAd = null;
              return;
            }
            setState(() {
              _isLoaded = true;
              _hasFailed = false;
              _isInteractive = false;
            });
            // Delay clickability by 1000ms after animated expansion to prevent
            // accidental taps while scrolling the Home tool feed.
            _interactiveTimer?.cancel();
            _interactiveTimer = Timer(const Duration(milliseconds: 1000), () {
              if (mounted && identical(_nativeAd, ad)) {
                setState(() => _isInteractive = true);
              }
            });
          },
          onAdFailedToLoad: (ad, err) {
            debugPrint('[AdNativeCard] Native ad failed to load: ${err.message}');
            ad.dispose();
            _isLoading = false;
            if (mounted) {
              setState(() {
                if (identical(_nativeAd, ad)) _nativeAd = null;
                _loadedBrightness = null;
                _isLoaded = false;
                _hasFailed = true;
                _isInteractive = false;
              });
              _scheduleRetry();
            }
          },
        ),
      );

      _loadedBrightness = brightness;
      _nativeAd = nativeAd;
      await nativeAd.load();
    } catch (e) {
      debugPrint('[AdNativeCard] Native ad load exception: $e');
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
      if (_nativeAd == null && !_isLoading) {
        setState(() => _hasFailed = false);
        _loadAd();
      }
    });
  }

  void _disposeActiveAd() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _interactiveTimer?.cancel();
    _interactiveTimer = null;
    _nativeAd?.dispose();
    _nativeAd = null;
    _loadedBrightness = null;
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
    ref.listen<bool>(isProProvider, (_, isPro) {
      if (isPro) {
        _disposeActiveAd();
      }
    });

    final isPro = ref.watch(isProProvider);
    if (isPro) {
      return const SizedBox.shrink();
    }

    final brightness = Theme.of(context).brightness;

    return LayoutBuilder(
      builder: (context, constraints) {
        final rawWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final fitsWidth = rawWidth.isFinite && rawWidth >= _minNativeWidth;

        final themeChanged = _nativeAd != null &&
            !_isLoading &&
            _loadedBrightness != null &&
            _loadedBrightness != brightness;

        final needsDispose =
            _nativeAd != null && !_isLoading && (!fitsWidth || themeChanged);

        if (needsDispose && !_frameActionScheduled) {
          _frameActionScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameActionScheduled = false;
            if (!mounted) return;
            _disposeActiveAd();
            setState(() => _hasFailed = false);
            if (fitsWidth) {
              _checkAndLoad();
            }
          });
        } else if (_isSupportedPlatform &&
            fitsWidth &&
            _nativeAd == null &&
            !_isLoading &&
            !_hasFailed &&
            !_frameActionScheduled) {
          _frameActionScheduled = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _frameActionScheduled = false;
            if (mounted) _checkAndLoad();
          });
        }

        final visible = _isSupportedPlatform &&
            fitsWidth &&
            !themeChanged &&
            _isLoaded &&
            _nativeAd != null;

        return AnimatedSize(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !visible
              ? const SizedBox.shrink()
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxNativeWidth),
                    child: Container(
                      height: 112,
                      margin: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .outlineVariant
                              .withValues(alpha: 0.5),
                        ),
                      ),
                      child: IgnorePointer(
                        ignoring: !_isInteractive,
                        child: AdWidget(ad: _nativeAd!),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}
