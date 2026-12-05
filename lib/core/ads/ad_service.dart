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
  Future<bool>? _initFuture;
  bool _isPro = false;
  bool _consentAttempted = false;

  InterstitialAd? _interstitialAd;
  DateTime? _interstitialLoadTime;
  bool _isInterstitialLoading = false;
  bool _isInterstitialShowing = false;
  bool _isRewardedLoading = false;
  bool _isRewardedShowing = false;
  int _interstitialRetryAttempt = 0;
  Timer? _interstitialRetryTimer;
  DateTime _lastInterstitialTime = DateTime.fromMillisecondsSinceEpoch(0);
  int _jobsSinceLastInterstitial = 0;

  AppOpenAd? _appOpenAd;
  bool _isAppOpenLoading = false;
  DateTime? _appOpenLoadTime;
  StreamSubscription<void>? _reconnectSub;

  static const int _maxLoadRetries = 2;
  static const List<Duration> _retryDelays = [
    Duration(seconds: 15),
    Duration(seconds: 45),
  ];

  /// AdMob interstitial ads expire ~60 minutes after loading; refresh before expiry.
  static const Duration maxInterstitialAge = Duration(minutes: 55);

  /// Frequency capping: minimum time between interstitial presentations.
  static const Duration minInterstitialInterval = Duration(minutes: 3);

  /// Frequency capping: minimum completed jobs between interstitials.
  int jobsInterval = 2;

  bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool get isInitialized => _initialized;

  /// Whether an optional Rewarded Video Ad can currently be offered to the user.
  /// Returns false for Pro users, unsupported platforms, unconfigured ad units,
  /// or while offline so the UI cleanly collapses to 0px with zero clutter.
  bool get canOfferRewardedAd =>
      isSupportedPlatform &&
      !_isPro &&
      PfAdIds.isConfigured(PfAdIds.rewarded) &&
      AdConnectivity.instance.isConnected;

  /// Updates Pro status immediately. When [isPro] becomes true, disposes any
  /// preloaded full-screen ads and halts background preloading.
  void setProStatus(bool isPro) {
    _isPro = isPro;
    if (isPro) {
      _interstitialRetryTimer?.cancel();
      _interstitialRetryTimer = null;
      _interstitialAd?.dispose();
      _interstitialAd = null;
      _interstitialLoadTime = null;
      _appOpenAd?.dispose();
      _appOpenAd = null;
      _appOpenLoadTime = null;
    } else if (_initialized && isSupportedPlatform) {
      if (_interstitialAd == null && !_isInterstitialLoading) {
        preloadInterstitial();
      }
    }
  }

  /// Safe initialization called at app startup.
  Future<void> initialize({bool isPro = false}) async {
    _isPro = isPro;
    if (_isPro) return;
    await ensureInitialized();
  }

  /// Ensures Google UMP consent (for EEA/UK/CH compliance) and Google Mobile
  /// Ads SDK initialization complete before any widget loads an ad.
  /// Returns `true` when SDK initialization succeeded on a supported mobile platform.
  Future<bool> ensureInitialized() {
    if (!isSupportedPlatform || _isPro) return Future.value(false);
    if (_initialized) return Future.value(true);
    return _initFuture ??= _doInitialize();
  }

  /// Gathers GDPR / EEA / UK consent via Google's User Messaging Platform (UMP)
  /// SDK when required. Fails gracefully offline or when no message is needed.
  Future<void> _gatherConsentIfNeeded() async {
    if (!isSupportedPlatform ||
        _isPro ||
        _consentAttempted ||
        !AdConnectivity.instance.isConnected) {
      return;
    }
    _consentAttempted = true;
    try {
      final completer = Completer<void>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () async {
          try {
            await ConsentForm.loadAndShowConsentFormIfRequired((formError) {
              if (formError != null) {
                debugPrint(
                  '[AdService] UMP consent form error: ${formError.message}',
                );
              }
            });
          } catch (e) {
            debugPrint('[AdService] UMP loadAndShow error: $e');
          } finally {
            if (!completer.isCompleted) completer.complete();
          }
        },
        (FormError error) {
          debugPrint('[AdService] UMP consent update failed: ${error.message}');
          // Allow re-trying consent on a later reconnect if the failure was offline.
          _consentAttempted = false;
          if (!completer.isCompleted) completer.complete();
        },
      );
      await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          debugPrint('[AdService] UMP consent update timed out; continuing.');
        },
      );
    } catch (e) {
      debugPrint('[AdService] UMP consent exception: $e');
    }
  }

  /// Whether Google UMP requires showing an "Ad privacy options" entry point
  /// in Settings (true for EEA/UK/Switzerland users when a CMP message is active).
  Future<bool> isPrivacyOptionsRequired() async {
    if (!isSupportedPlatform || _isPro) return false;
    try {
      final status = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      return status == PrivacyOptionsRequirementStatus.required;
    } catch (_) {
      return false;
    }
  }

  /// Presents Google UMP's privacy options form so users can update consent.
  Future<void> showPrivacyOptionsForm() async {
    if (!isSupportedPlatform) return;
    try {
      final completer = Completer<void>();
      await ConsentForm.showPrivacyOptionsForm((formError) {
        if (formError != null) {
          debugPrint(
            '[AdService] UMP privacy options error: ${formError.message}',
          );
        }
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {},
      );
    } catch (e) {
      debugPrint('[AdService] showPrivacyOptionsForm exception: $e');
    }
  }

  Future<bool> _doInitialize() async {
    try {
      await AdConnectivity.instance.initialize();
      await _gatherConsentIfNeeded();
      if (_isPro) {
        _initFuture = null;
        return false;
      }
      await MobileAds.instance.initialize();
      _initialized = true;
      _initConnectivityListener();
      if (!_isPro) {
        preloadInterstitial();
      }
      return true;
    } catch (e) {
      debugPrint('[AdService] MobileAds initialization failed: $e');
      _initFuture = null;
      return false;
    }
  }

  void _initConnectivityListener() {
    _reconnectSub?.cancel();
    AdConnectivity.instance.initialize();
    _reconnectSub = AdConnectivity.instance.onReconnected.listen((_) {
      if (_isPro) return;
      debugPrint('[AdService] Network reconnected. Auto-preloading missing ads...');
      if (!_consentAttempted) {
        unawaited(_gatherConsentIfNeeded());
      }
      _interstitialRetryAttempt = 0;
      if (_interstitialAd == null && !_isInterstitialLoading) {
        preloadInterstitial();
      }
    });
  }

  bool _isInterstitialExpired(DateTime now) {
    final loadedAt = _interstitialLoadTime;
    if (loadedAt == null) return false;
    return now.difference(loadedAt) >= maxInterstitialAge;
  }

  /// Preloads an Interstitial ad in the background.
  void preloadInterstitial() {
    if (!isSupportedPlatform ||
        _isPro ||
        !_initialized ||
        _isInterstitialLoading ||
        _interstitialAd != null ||
        !AdConnectivity.instance.isConnected) {
      return;
    }
    final unitId = PfAdIds.interstitial;
    if (!PfAdIds.isConfigured(unitId)) return;

    _isInterstitialLoading = true;
    _interstitialRetryTimer?.cancel();
    _interstitialRetryTimer = null;

    InterstitialAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _isInterstitialLoading = false;
          _interstitialRetryAttempt = 0;
          if (_isPro) {
            ad.dispose();
            return;
          }
          _interstitialAd = ad;
          _interstitialLoadTime = DateTime.now();
          _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (adInstance) {
              _isInterstitialShowing = false;
              adInstance.dispose();
              if (identical(_interstitialAd, adInstance)) {
                _interstitialAd = null;
                _interstitialLoadTime = null;
              }
              preloadInterstitial();
            },
            onAdFailedToShowFullScreenContent: (adInstance, err) {
              _isInterstitialShowing = false;
              adInstance.dispose();
              if (identical(_interstitialAd, adInstance)) {
                _interstitialAd = null;
                _interstitialLoadTime = null;
              }
              preloadInterstitial();
            },
          );
        },
        onAdFailedToLoad: (err) {
          debugPrint('[AdService] Interstitial failed to load: ${err.message}');
          _interstitialAd = null;
          _interstitialLoadTime = null;
          _isInterstitialLoading = false;
          _scheduleInterstitialRetry();
        },
      ),
    );
  }

  void _scheduleInterstitialRetry() {
    if (_isPro ||
        _interstitialRetryAttempt >= _maxLoadRetries ||
        !AdConnectivity.instance.isConnected) {
      return;
    }
    final delay = _retryDelays[_interstitialRetryAttempt];
    _interstitialRetryAttempt++;
    _interstitialRetryTimer?.cancel();
    _interstitialRetryTimer = Timer(delay, () {
      if (!_isPro && _interstitialAd == null && !_isInterstitialLoading) {
        preloadInterstitial();
      }
    });
  }

  /// Shows an interstitial after a tool job finishes, respecting frequency caps
  /// and AdMob's 60-minute ad validity window.
  ///
  /// Returns `true` when an interstitial is actually being presented, or `false`
  /// when skipped (Pro, frequency cap, offline, or no ad ready).
  bool showJobCompletionInterstitial({
    required bool isPro,
    VoidCallback? onDismissed,
  }) {
    if (isPro ||
        _isPro ||
        !isSupportedPlatform ||
        _isInterstitialShowing ||
        _isRewardedShowing) {
      onDismissed?.call();
      return false;
    }

    _jobsSinceLastInterstitial++;

    // Guard: Require at least [jobsInterval] completed jobs since last ad
    if (_jobsSinceLastInterstitial < jobsInterval) {
      debugPrint(
        '[AdService] Job completed ($_jobsSinceLastInterstitial/$jobsInterval). Waiting for threshold.',
      );
      onDismissed?.call();
      return false;
    }

    final now = DateTime.now();

    // Discard stale interstitials older than 55 minutes before attempting show.
    if (_interstitialAd != null && _isInterstitialExpired(now)) {
      _interstitialAd?.dispose();
      _interstitialAd = null;
      _interstitialLoadTime = null;
      preloadInterstitial();
      onDismissed?.call();
      return false;
    }

    final timePassed =
        now.difference(_lastInterstitialTime) >= minInterstitialInterval;

    debugPrint(
      '[AdService] Job completed ($_jobsSinceLastInterstitial since last ad). '
      'timePassed=$timePassed, hasAd=${_interstitialAd != null}',
    );

    if (timePassed && _interstitialAd != null) {
      final ad = _interstitialAd!;
      _interstitialAd = null; // Consume reference before showing
      _interstitialLoadTime = null;
      _isInterstitialShowing = true;
      _lastInterstitialTime = now;
      _jobsSinceLastInterstitial = 0;

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (adInstance) {
          _isInterstitialShowing = false;
          adInstance.dispose();
          preloadInterstitial();
          onDismissed?.call();
        },
        onAdFailedToShowFullScreenContent: (adInstance, error) {
          _isInterstitialShowing = false;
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
      return true;
    } else {
      // Ensure we have one ready for the next eligible job
      if (_interstitialAd == null && !_isInterstitialLoading) {
        _interstitialRetryAttempt = 0;
        preloadInterstitial();
      }
      onDismissed?.call();
      return false;
    }
  }

  /// Displays an opt-in Rewarded Video Ad to unlock a perk.
  void showRewardedAd({
    required bool isPro,
    required void Function(RewardItem reward) onEarnedReward,
    VoidCallback? onDismissed,
    VoidCallback? onFailedToLoad,
  }) {
    if (isPro || _isPro) {
      // Pro users get the perk directly without watching an ad
      onEarnedReward(RewardItem(1, 'pro_direct_access'));
      return;
    }

    final unitId = PfAdIds.rewarded;
    if (!isSupportedPlatform ||
        !PfAdIds.isConfigured(unitId) ||
        !AdConnectivity.instance.isConnected ||
        _isRewardedLoading ||
        _isRewardedShowing ||
        _isInterstitialShowing) {
      onFailedToLoad?.call();
      return;
    }

    _isRewardedLoading = true;
    ensureInitialized().then((ready) {
      if (!ready || _isPro) {
        _isRewardedLoading = false;
        onFailedToLoad?.call();
        return;
      }
      RewardedAd.load(
        adUnitId: unitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _isRewardedLoading = false;
            if (_isPro) {
              ad.dispose();
              onEarnedReward(RewardItem(1, 'pro_direct_access'));
              return;
            }
            _isRewardedShowing = true;
            ad.fullScreenContentCallback = FullScreenContentCallback(
              onAdDismissedFullScreenContent: (adInstance) {
                _isRewardedShowing = false;
                adInstance.dispose();
                onDismissed?.call();
              },
              onAdFailedToShowFullScreenContent: (adInstance, error) {
                _isRewardedShowing = false;
                adInstance.dispose();
                onFailedToLoad?.call();
              },
            );

            ad.setImmersiveMode(false);
            ad.show(
              onUserEarnedReward: (_, reward) {
                onEarnedReward(reward);
              },
            );
          },
          onAdFailedToLoad: (err) {
            _isRewardedLoading = false;
            debugPrint('[AdService] Rewarded ad failed to load: ${err.message}');
            onFailedToLoad?.call();
          },
        ),
      );
    });
  }

  /// Preloads an App Open ad in the background (call only if App Open ads are
  /// actively shown, to preserve AdMob show rate).
  void preloadAppOpenAd() {
    if (!isSupportedPlatform ||
        _isPro ||
        !_initialized ||
        _isAppOpenLoading ||
        _appOpenAd != null ||
        !AdConnectivity.instance.isConnected) {
      return;
    }
    final unitId = PfAdIds.appOpen;
    if (!PfAdIds.isConfigured(unitId)) return;

    _isAppOpenLoading = true;

    AppOpenAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _isAppOpenLoading = false;
          if (_isPro) {
            ad.dispose();
            return;
          }
          _appOpenAd = ad;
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
    if (isPro || _isPro || !isSupportedPlatform) {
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
    _interstitialRetryTimer?.cancel();
    _interstitialRetryTimer = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _interstitialLoadTime = null;
    _isInterstitialShowing = false;
    _isRewardedLoading = false;
    _isRewardedShowing = false;
    _appOpenAd?.dispose();
    _appOpenAd = null;
    _appOpenLoadTime = null;
  }
}
