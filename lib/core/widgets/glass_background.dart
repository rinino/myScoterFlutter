import 'dart:ui';
import 'package:flutter/material.dart';

class GlassBackground extends StatelessWidget {
  final Color primaryColor;
  final Color secondaryColor;

  const GlassBackground({
    super.key,
    this.primaryColor = Colors.blue,
    this.secondaryColor = Colors.cyan,
  });

  @override
  Widget build(BuildContext context) {
    // Colore di fondo base in base al tema (chiaro/scuro)
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.black : Colors.grey.shade100;

    // Opacità dei bagliori: più marcata in dark mode, più delicata in light
    final glowOpacity = isDark ? 0.15 : 0.12;
    final mediaSize = MediaQuery.sizeOf(context);

    // RepaintBoundary: lo sfondo è statico, così non viene ridisegnato
    // (e ri-sfocato) a ogni ricostruzione della schermata
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.hasBoundedWidth ? constraints.maxWidth : mediaSize.width;
          final h = constraints.hasBoundedHeight ? constraints.maxHeight : mediaSize.height;

          // Dimensioni proporzionali allo schermo (come nella versione Swift)
          final primarySize = w * 0.9;
          final secondarySize = w * 0.7;

          return Stack(
            children: [
              // Sfondo solido base
              Container(color: backgroundColor),

              // Bagliore in alto a sinistra
              Positioned(
                left: w / 2 - primarySize / 2 - w * 0.2,
                top: h / 2 - primarySize / 2 - h * 0.1,
                child: _glow(
                  color: primaryColor,
                  size: primarySize,
                  blur: 60,
                  opacity: glowOpacity,
                ),
              ),

              // Bagliore in basso a destra
              Positioned(
                left: w / 2 - secondarySize / 2 + w * 0.4,
                top: h / 2 - secondarySize / 2 + h * 0.5,
                child: _glow(
                  color: secondaryColor,
                  size: secondarySize,
                  blur: 50,
                  opacity: glowOpacity,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Cerchio sfocato: la sfocatura è applicata solo al cerchio,
  /// non a tutto lo schermo (risparmio di batteria rispetto al vecchio BackdropFilter).
  Widget _glow({
    required Color color,
    required double size,
    required double blur,
    required double opacity,
  }) {
    return ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color.withOpacity(opacity),
        ),
      ),
    );
  }
}
