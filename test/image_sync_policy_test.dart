import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/core/services/image_sync_policy.dart';

void main() {
  group('shouldClearLocalImagesOnUserChange', () {
    test('non cancella se non c\'era un utente precedente', () {
      expect(shouldClearLocalImagesOnUserChange(null, 'uidA'), isFalse);
    });

    test('non cancella quando l\'account è lo stesso', () {
      expect(shouldClearLocalImagesOnUserChange('uidA', 'uidA'), isFalse);
    });

    test('cancella quando cambia account', () {
      expect(shouldClearLocalImagesOnUserChange('uidA', 'uidB'), isTrue);
    });

    test('cancella al logout (nessun nuovo utente)', () {
      expect(shouldClearLocalImagesOnUserChange('uidA', null), isTrue);
    });
  });

  group('shouldRetryImageDownload', () {
    test('non ritenta se il file non esiste', () {
      expect(shouldRetryImageDownload('object-not-found'), isFalse);
    });

    test('non ritenta senza permessi', () {
      expect(shouldRetryImageDownload('unauthorized'), isFalse);
      expect(shouldRetryImageDownload('permission-denied'), isFalse);
    });

    test('ritenta sugli errori transitori', () {
      expect(shouldRetryImageDownload('network-request-failed'), isTrue);
      expect(shouldRetryImageDownload('unknown'), isTrue);
      expect(shouldRetryImageDownload(null), isTrue);
    });
  });

  group('imageDownloadRetryDelay', () {
    test('cresce in modo esponenziale', () {
      expect(imageDownloadRetryDelay(1), const Duration(milliseconds: 400));
      expect(imageDownloadRetryDelay(2), const Duration(milliseconds: 800));
      expect(imageDownloadRetryDelay(3), const Duration(milliseconds: 1600));
    });

    test('è limitato a 3 secondi', () {
      expect(imageDownloadRetryDelay(10), const Duration(seconds: 3));
    });
  });

  test('massimo 3 tentativi di download', () {
    expect(imageDownloadMaxAttempts, 3);
  });
}
