/// Numero massimo di tentativi per scaricare un'immagine da Firebase Storage.
const int imageDownloadMaxAttempts = 3;

/// Errori deterministici: ritentare non cambia l'esito.
const Set<String> _permanentImageErrors = {
  'object-not-found',
  'unauthorized',
  'permission-denied',
  'canceled',
};

/// `true` se l'errore di download può essere transitorio e vale la pena
/// riprovare (rete assente, DNS, timeout...).
bool shouldRetryImageDownload(String? errorCode) =>
    errorCode == null || !_permanentImageErrors.contains(errorCode);

/// Attesa prima del tentativo successivo: 400 ms, 800 ms, 1600 ms... con un
/// tetto di 3 secondi.
Duration imageDownloadRetryDelay(int failedAttempt) {
  const baseMs = 400;
  const capMs = 3000;
  final exponent = failedAttempt < 1 ? 0 : failedAttempt - 1;
  final ms = baseMs * (1 << exponent);
  return Duration(milliseconds: ms > capMs ? capMs : ms);
}

/// Le immagini locali vanno cancellate solo quando l'utente è cambiato
/// davvero: un nuovo login sullo stesso account non deve svuotare la cache.
bool shouldClearLocalImagesOnUserChange(String? previousUid, String? newUid) =>
    previousUid != null && previousUid != newUid;
