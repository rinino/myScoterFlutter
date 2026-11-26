/// Calcola la dimensione di decodifica in pixel fisici per `cacheWidth` /
/// `cacheHeight` di `Image`.
///
/// Restituisce `null` quando la dimensione non è utilizzabile: alcuni widget
/// passano `double.infinity` per occupare tutta la larghezza disponibile e in
/// quel caso non esiste una dimensione di cache calcolabile.
int? decodeImageCacheSize(double? logicalSize, double devicePixelRatio) {
  if (logicalSize == null || !logicalSize.isFinite || logicalSize <= 0) {
    return null;
  }
  if (!devicePixelRatio.isFinite || devicePixelRatio <= 0) {
    return null;
  }
  final px = (logicalSize * devicePixelRatio).round();
  return px > 0 ? px : null;
}
