import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_ids.dart';

/// App-wide Ad lifecycle and presentation manager for PureFile.
class AdService {
  AdService._();

  static final AdService instance = AdService._();

  bool _initialized = false;
  InterstitialAd? _interstitialAd;
  bool _isInterstitialLoading = false;
  DateTime _lastInterstitialTime = DateTime.now();
  int _completedJobsCount = 0;

  /// Frequency capping: minimum time between interstitial presentations.
  static const Duration minInterstitialInterval = Duration(minutes: 3);

  /// Frequency capping: minimum completed jobs between interstitials.
  static const int jobsInterval = 2;

  bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Safe initialization called at app startup.
  Future<void> initialize() async {
    if (_initialized || !isSupportedPlatform) return;
    try {
      await MobileAds.instance.initialize();
      _initialized = true;
      preloadInterstitial();
    } catch (e) {
      debugPrint('[AdService] MobileAds initialization failed: $e');
    }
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
      onDismissed?.call();
      return;
    }

    final now = DateTime.now();
    final timePassed =
        now.difference(_lastInterstitialTime) >= minInterstitialInterval;
    final jobThresholdReached = _completedJobsCount % jobsInterval == 0;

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

  void dispose() {
    _interstitialAd?.dispose();
    _interstitialAd = null;
  }
}
