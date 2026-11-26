import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:myscooter/core/ads/ad_config.dart';

/// Gestisce banner e interstitial, con la stessa logica della versione Swift.
///
/// - Banner: in basso, su tutte le schermate, solo dopo l'onboarding.
/// - Interstitial: un video ogni 3 rifornimenti/manutenzioni salvati, uno ogni
///   2 documenti salvati, uno dopo la condivisione del PDF dello scooter.
class AdManager {
  static final AdManager shared = AdManager._internal();
  AdManager._internal();

  static const int _activityThreshold = 3;
  static const int _documentThreshold = 2;
  static const Duration _showDelay = Duration(milliseconds: 500);

  static const String _activityCounterKey = 'activityCounter';
  static const String _documentCounterKey = 'documentCounter';

  /// True quando il banner deve occupare il fondo dello schermo
  /// (onboarding completato e nessun acquisto "rimuovi pubblicità").
  final ValueNotifier<bool> bannerVisible = ValueNotifier<bool>(false);

  /// Il banner viene pubblicato qui solo quando è effettivamente caricato.
  final ValueNotifier<BannerAd?> bannerAd = ValueNotifier<BannerAd?>(null);

  InterstitialAd? _interstitial;
  bool _isLoadingInterstitial = false;
  bool _isAdFree = false;
  bool _isInitialized = false;
  Future<void>? _initFuture;

  bool get isInitialized => _isInitialized;

  /// Non bloccante: `main()` la chiama senza attendere, così non rallenta l'avvio.
  Future<void> initialize({required bool hasSeenOnboarding}) =>
      _initFuture ??= _initialize(hasSeenOnboarding);

  Future<void> _initialize(bool hasSeenOnboarding) async {
    final prefs = await SharedPreferences.getInstance();
    _isAdFree = prefs.getBool('isAdFree') ?? false;
    bannerVisible.value = hasSeenOnboarding && !_isAdFree;

    try {
      await MobileAds.instance.initialize();
      _isInitialized = true;
      if (bannerVisible.value) _loadBanner();
      loadInterstitial();
    } catch (e) {
      debugPrint('ADR: Errore inizializzazione AdMob: $e');
    }
  }

  /// Chiamata quando l'utente completa l'onboarding: da quel momento il banner
  /// resta visibile in fondo all'app (come il ContentView di Swift).
  Future<void> onOnboardingCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('hasSeenOnboarding', true);
    if (_isAdFree) return;
    bannerVisible.value = true;
    _loadBanner();
  }

  void _loadBanner() {
    if (!_isInitialized || _isAdFree || bannerAd.value != null) return;

    final banner = BannerAd(
      adUnitId: AdConfig.bannerUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          bannerAd.value = ad as BannerAd;
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          debugPrint('ADR: Banner non caricato: $error');
        },
      ),
    );
    banner.load();
  }

  void loadInterstitial() {
    if (!_isInitialized || _isAdFree || _isLoadingInterstitial || _interstitial != null) return;

    _isLoadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: AdConfig.interstitialUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _isLoadingInterstitial = false;
          _interstitial = ad;
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              _interstitial = null;
              loadInterstitial();
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              ad.dispose();
              _interstitial = null;
              debugPrint('ADR: Interstitial non mostrato: $error');
              loadInterstitial();
            },
          );
        },
        onAdFailedToLoad: (error) {
          _isLoadingInterstitial = false;
          debugPrint('ADR: Interstitial non caricato: $error');
        },
      ),
    );
  }

  /// Mostra il video se è pronto; se non lo è lo ricarica per la prossima volta.
  bool showInterstitial() {
    if (!_isInitialized || _isAdFree) return false;
    final ad = _interstitial;
    if (ad == null) {
      loadInterstitial();
      return false;
    }
    _interstitial = null;
    ad.show();
    return true;
  }

  /// Rifornimenti e manutenzioni: un video ogni 3 salvataggi (come su iOS).
  Future<void> registerActivityAndMaybeShowAd() =>
      _registerAction(_activityCounterKey, _activityThreshold);

  /// Documenti: un video ogni 2 salvataggi (come su iOS).
  Future<void> registerDocumentAndMaybeShowAd() =>
      _registerAction(_documentCounterKey, _documentThreshold);

  Future<void> _registerAction(String counterKey, int threshold) async {
    if (_isAdFree) return;

    final prefs = await SharedPreferences.getInstance();
    final count = (prefs.getInt(counterKey) ?? 0) + 1;

    if (count < threshold) {
      await prefs.setInt(counterKey, count);
      return;
    }

    await prefs.setInt(counterKey, 0);
    // Piccolo ritardo per lasciar chiudere la schermata prima del video
    await Future.delayed(_showDelay);
    showInterstitial();
  }

  /// Dopo la condivisione del PDF (come in Swift).
  Future<void> showInterstitialAfterDelay() async {
    if (_isAdFree) return;
    await Future.delayed(_showDelay);
    showInterstitial();
  }
}
