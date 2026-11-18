import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_connectivity.dart';
import 'ad_ids.dart';

/// App-wide Ad lifecycle and presentation manager for PureFile.
class AdService {
  AdService._();

  static final AdService instance = AdService._();

  bool _initialized = false;
  InterstitialAd? _interstitialAd;
  bool _isInterstitialLoading = false;
  DateTime _lastInterstitialTime = DateTime.fromMillisecondsSinceEpoch(0);
  int _completedJobsCount = 0;

  AppOpenAd? _appOpenAd;
  bool _isAppOpenLoading = false;
  DateTime? _appOpenLoadTime;
  StreamSubscription<void>? _reconnectSub;

  /// Frequency capping: minimum time between interstitial presentations.
  static const Duration minInterstitialInterval = Duration(minutes: 3);

  /// Frequency capping: minimum completed jobs between interstitials.
  int jobsInterval = 2;

  bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Safe initialization called at app startup.
  Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
      preloadInterstitial();
      preloadAppOpenAd();
      _initConnectivityListener();
    } catch (e) {
      debugPrint('[AdService] MobileAds initialization failed: $e');
    }
  }

  void _initConnectivityListener() {
    _reconnectSub?.cancel();
    AdConnectivity.instance.initialize();
    _reconnectSub = AdConnectivity.instance.onReconnected.listen((_) {
      debugPrint('[AdService] Network reconnected. Auto-preloading missing ads...');
      if (_interstitialAd == null && !_isInterstitialLoading) {
        preloadInterstitial();
      }
      if (_appOpenAd == null && !_isAppOpenLoading) {
        preloadAppOpenAd();
      }
    });
  }

  /// Preloads an Interstitial ad in the background.
  void preloadInterstitial() {
    if (!isSupportedPlatform || _isInterstitialLoading || _interstitialAd != null) {
      return;
    }
    _isInterstitialLoading = true;

    InterstitialAd.load(
      adUnitId: PfAdIds.interstitial,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _interstitialAd = ad;
          _isInterstitialLoading = false;
          _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              _interstitialAd = null;
              preloadInterstitial();
            },
            onAdFailedToShowFullScreenContent: (ad, err) {
              ad.dispose();
              _interstitialAd = null;
              preloadInterstitial();
            },
          );
        },
        onAdFailedToLoad: (err) {
          debugPrint('[AdService] Interstitial failed to load: ${err.message}');
          _interstitialAd = null;
          _isInterstitialLoading = false;
        },
      ),
    );
  }

  /// Shows an interstitial after a tool job finishes, respecting frequency caps.
  void showJobCompletionInterstitial({
    required bool isPro,
    VoidCallback? onDismissed,
  }) {
    if (isPro || !isSupportedPlatform) {
      onDismissed?.call();
      return;
    }

    _completedJobsCount++;

    // Guard: Require at least 2 completed jobs across the session
    if (_completedJobsCount < jobsInterval) {
      debugPrint('[AdService] Job completed ($_completedJobsCount/$jobsInterval). Waiting for threshold.');
      onDismissed?.call();
      return;
    }

    final now = DateTime.now();
    final timePassed =
        now.difference(_lastInterstitialTime) >= minInterstitialInterval;
    final jobThresholdReached = _completedJobsCount % jobsInterval == 0;

    debugPrint(
      '[AdService] Job completed ($_completedJobsCount). '
      'timePassed=$timePassed, jobThresholdReached=$jobThresholdReached, hasAd=${_interstitialAd != null}',
    );

    if (timePassed && jobThresholdReached && _interstitialAd != null) {
      final ad = _interstitialAd!;
      _interstitialAd = null; // Consume reference before showing
      _lastInterstitialTime = now;

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (adInstance) {
          adInstance.dispose();
          preloadInterstitial();
          onDismissed?.call();
        },
        onAdFailedToShowFullScreenContent: (adInstance, error) {
          adInstance.dispose();
          preloadInterstitial();
          onDismissed?.call();
        },
      );

      // Explicitly disable immersive mode to guarantee that Android system
      // navigation controls (Back button / gesture bar) and status bar remain
      // visible and accessible to the user at all times.
      ad.setImmersiveMode(false);
      ad.show();
    } else {
      // Ensure we have one ready for the next interval
      if (_interstitialAd == null && !_isInterstitialLoading) {
        preloadInterstitial();
      }
      onDismissed?.call();
    }
  }

  /// Displays an opt-in Rewarded Video Ad to unlock a perk.
  void showRewardedAd({
    required bool isPro,
    required void Function(RewardItem reward) onEarnedReward,
    VoidCallback? onDismissed,
    VoidCallback? onFailedToLoad,
  }) {
    if (isPro) {
      // Pro users get the perk directly without watching an ad
      onEarnedReward(RewardItem(1, 'pro_direct_access'));
      return;
    }

    if (!isSupportedPlatform) {
      onFailedToLoad?.call();
      return;
    }

    RewardedAd.load(
      adUnitId: PfAdIds.rewarded,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (adInstance) {
              adInstance.dispose();
              onDismissed?.call();
            },
            onAdFailedToShowFullScreenContent: (adInstance, error) {
              adInstance.dispose();
              onDismissed?.call();
            },
          );

          ad.show(
            onUserEarnedReward: (_, reward) {
              onEarnedReward(reward);
            },
          );
        },
        onAdFailedToLoad: (err) {
          debugPrint('[AdService] Rewarded ad failed to load: ${err.message}');
          onFailedToLoad?.call();
        },
      ),
    );
  }

  /// Preloads an App Open ad in the background.
  void preloadAppOpenAd() {
    if (!isSupportedPlatform || _isAppOpenLoading || _appOpenAd != null) {
      return;
    }
    _isAppOpenLoading = true;

    AppOpenAd.load(
      adUnitId: PfAdIds.appOpen,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _appOpenAd = ad;
          _isAppOpenLoading = false;
          _appOpenLoadTime = DateTime.now();
        },
        onAdFailedToLoad: (err) {
          debugPrint('[AdService] AppOpen failed to load: ${err.message}');
          _appOpenAd = null;
          _isAppOpenLoading = false;
        },
      ),
    );
  }

  /// Shows the App Open ad if available, respecting AdMob's 4-hour validity window.
  void showAppOpenAdIfAvailable({
    required bool isPro,
    VoidCallback? onDismissed,
  }) {
    if (isPro || !isSupportedPlatform) {
      onDismissed?.call();
      return;
    }

    if (_appOpenAd == null) {
      preloadAppOpenAd();
      onDismissed?.call();
      return;
    }

    if (_appOpenLoadTime != null &&
        DateTime.now().difference(_appOpenLoadTime!) >= const Duration(hours: 4)) {
      _appOpenAd?.dispose();
      _appOpenAd = null;
      preloadAppOpenAd();
      onDismissed?.call();
      return;
    }

    final ad = _appOpenAd!;
    _appOpenAd = null;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (adInstance) {
        adInstance.dispose();
        preloadAppOpenAd();
        onDismissed?.call();
      },
      onAdFailedToShowFullScreenContent: (adInstance, error) {
        adInstance.dispose();
        preloadAppOpenAd();
        onDismissed?.call();
      },
    );

    ad.setImmersiveMode(false);
    ad.show();
  }

  void dispose() {
    _reconnectSub?.cancel();
    _reconnectSub = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _appOpenAd?.dispose();
    _appOpenAd = null;
  }
}
