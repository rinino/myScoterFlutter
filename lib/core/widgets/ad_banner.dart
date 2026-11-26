import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'package:myscooter/core/ads/ad_manager.dart';

/// Banner AdMob in fondo all'app, come il `ContentView` della versione Swift.
///
/// Occupa 50pt (altezza standard del banner) più l'area della barra di sistema,
/// così il contenuto non "salta" quando l'annuncio finisce di caricare.
class AdBanner extends StatelessWidget {
  const AdBanner({super.key});

  static const double _height = 50;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AdManager.shared.bannerVisible,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();

        return Container(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: _height,
              child: ValueListenableBuilder<BannerAd?>(
                valueListenable: AdManager.shared.bannerAd,
                builder: (context, ad, _) {
                  if (ad == null) return const SizedBox.shrink();
                  return Center(
                    child: SizedBox(
                      width: ad.size.width.toDouble(),
                      height: _height,
                      child: AdWidget(ad: ad),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
