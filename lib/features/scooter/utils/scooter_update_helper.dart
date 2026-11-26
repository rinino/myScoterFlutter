import '../model/scooter.dart';

/// Aggiorna lo scooter e traduce sia il `false` sia le eccezioni in un unico
/// esito negativo, così la UI non può mostrare un falso successo.
Future<bool> tryUpdateScooter({
  required Future<bool> Function(Scooter scooter) update,
  required Scooter scooter,
}) async {
  try {
    return await update(scooter);
  } catch (_) {
    return false;
  }
}
