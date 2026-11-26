import 'package:flutter/foundation.dart';

/// ID AdMob dell'app **Android** (l'app Flutter non viene distribuita su iOS).
class AdConfig {
  const AdConfig._();

  // --- ID di produzione (console AdMob, app Android) ---
  static const String androidAppId = 'ca-app-pub-2971296840248541~5643894596';
  static const String _androidBannerId = 'ca-app-pub-2971296840248541/4455256807';
  static const String _androidInterstitialId = 'ca-app-pub-2971296840248541/7270615696';

  // --- ID di test ufficiali Google ---
  static const String _testBannerId = 'ca-app-pub-3940256099942544/6300978111';
  static const String _testInterstitialId = 'ca-app-pub-3940256099942544/1033173712';

  /// In debug usiamo gli annunci di test: cliccare i propri annunci reali è
  /// traffico invalido e può far sospendere l'account AdMob.
  /// Metti `true` solo per una verifica manuale e consapevole.
  static const bool useRealAdsInDebug = false;

  static bool get _useTestAds => kDebugMode && !useRealAdsInDebug;

  static String get bannerUnitId => _useTestAds ? _testBannerId : _androidBannerId;
  static String get interstitialUnitId => _useTestAds ? _testInterstitialId : _androidInterstitialId;
}
