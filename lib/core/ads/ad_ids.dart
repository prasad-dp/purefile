import 'package:flutter/foundation.dart';

/// Centralized Google AdMob unit IDs for PureFile.
///
/// By default, [useTestAds] is true and uses Google's official, guaranteed test
/// ad unit IDs for Android and iOS. When ready for production, set [useTestAds]
/// to false and enter your live AdMob ad unit IDs below.
abstract final class PfAdIds {
  /// Toggle this to false once production AdMob IDs are available.
  static const bool useTestAds = true;

  // ===========================================================================
  // GOOGLE ADMOB OFFICIAL TEST AD UNIT IDS
  // ===========================================================================
  static const String _testAndroidBanner = 'ca-app-pub-3940256099942544/6300978111';
  static const String _testAndroidInterstitial = 'ca-app-pub-3940256099942544/1033173712';
  static const String _testAndroidRewarded = 'ca-app-pub-3940256099942544/5224354917';
  static const String _testAndroidNative = 'ca-app-pub-3940256099942544/2247696110';
  static const String _testAndroidAppOpen = 'ca-app-pub-3940256099942544/9257395921';

  static const String _testIosBanner = 'ca-app-pub-3940256099942544/2934735716';
  static const String _testIosInterstitial = 'ca-app-pub-3940256099942544/4411468910';
  static const String _testIosRewarded = 'ca-app-pub-3940256099942544/1712485313';
  static const String _testIosNative = 'ca-app-pub-3940256099942544/3986624511';
  static const String _testIosAppOpen = 'ca-app-pub-3940256099942544/5575463023';

  // ===========================================================================
  // PRODUCTION ADMOB AD UNIT IDS (Replace these when creating in AdMob console)
  // ===========================================================================
  static const String _prodAndroidBanner = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodAndroidInterstitial = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodAndroidRewarded = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodAndroidNative = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodAndroidAppOpen = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';

  static const String _prodIosBanner = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodIosInterstitial = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodIosRewarded = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodIosNative = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';
  static const String _prodIosAppOpen = 'ca-app-pub-XXXXXXXXXXXXXXXX/XXXXXXXXXX';

  /// Banner Ad Unit ID based on platform and environment.
  static String get banner {
    if (useTestAds || kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testIosBanner
          : _testAndroidBanner;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _prodIosBanner
        : _prodAndroidBanner;
  }

  /// Interstitial Ad Unit ID based on platform and environment.
  static String get interstitial {
    if (useTestAds || kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testIosInterstitial
          : _testAndroidInterstitial;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _prodIosInterstitial
        : _prodAndroidInterstitial;
  }

  /// Rewarded Ad Unit ID based on platform and environment.
  static String get rewarded {
    if (useTestAds || kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testIosRewarded
          : _testAndroidRewarded;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _prodIosRewarded
        : _prodAndroidRewarded;
  }

  /// Native Ad Unit ID based on platform and environment.
  static String get native {
    if (useTestAds || kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testIosNative
          : _testAndroidNative;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _prodIosNative
        : _prodAndroidNative;
  }

  /// App Open Ad Unit ID based on platform and environment.
  static String get appOpen {
    if (useTestAds || kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testIosAppOpen
          : _testAndroidAppOpen;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _prodIosAppOpen
        : _prodAndroidAppOpen;
  }
}
