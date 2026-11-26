import 'dart:ui';
import 'package:flutter/material.dart';

class CustomGlassCard extends StatelessWidget {
  final Widget child;
  final List<Color> borderColors;

  const CustomGlassCard({
    super.key,
    required this.child,
    required this.borderColors,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Bordo sottilissimo (0.5pt) come nella versione Swift: dà il tocco "nativo" Apple
    const double borderWidth = 0.5;

    // Il Container esterno crea l'ombra e il bordo a gradiente
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: borderColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            // Ombra molto più morbida della precedente (era 0.3 fisso)
            color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      // Il padding simula lo spessore del bordo
      padding: const EdgeInsets.all(borderWidth),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24 - borderWidth),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), // Sfocatura vetro
          child: Container(
            // Vetro più leggero (equivalente di .thinMaterial in Swift)
            color: Theme.of(context).scaffoldBackgroundColor.withOpacity(0.5),
            child: child,
          ),
        ),
      ),
    );
  }
}
