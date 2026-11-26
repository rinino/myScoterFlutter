/// Targhe italiane e straniere possono avere lunghezze diverse:
/// le moto hanno 5-7 caratteri, le auto 7, ma esistono anche targhe
/// storiche a 8 caratteri (es. `LU091844`). La validazione deve quindi
/// accettare i dati già esistenti e non bloccare il salvataggio.
///
/// Regole:
/// - almeno 2 e al massimo 15 caratteri alfanumerici;
/// - spazi, punti e trattini sono considerati separatori e ignorati.
bool isValidLicensePlate(String? value) {
  if (value == null) return false;
  final cleaned = value.replaceAll(RegExp(r'[\s.\-]'), '');
  if (cleaned.isEmpty) return false;
  return RegExp(r'^[A-Za-z0-9]{2,15}$').hasMatch(cleaned);
}
