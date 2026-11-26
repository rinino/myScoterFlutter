import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/features/scooter/utils/license_plate_validator.dart';

void main() {
  group('isValidLicensePlate', () {
    test('accetta la targa italiana a 8 caratteri della Vespa', () {
      expect(isValidLicensePlate('LU091844'), isTrue);
    });

    test('accetta i formati moto e auto più comuni', () {
      expect(isValidLicensePlate('AB12345'), isTrue);
      expect(isValidLicensePlate('AB123CD'), isTrue);
      expect(isValidLicensePlate('ab123cd'), isTrue);
    });

    test('ignora spazi, punti e trattini usati come separatori', () {
      expect(isValidLicensePlate('AB 123 CD'), isTrue);
      expect(isValidLicensePlate('AB-123-CD'), isTrue);
      expect(isValidLicensePlate('AB.123.CD'), isTrue);
    });

    test('rifiuta valori vuoti o troppo corti', () {
      expect(isValidLicensePlate(null), isFalse);
      expect(isValidLicensePlate(''), isFalse);
      expect(isValidLicensePlate('   '), isFalse);
      expect(isValidLicensePlate('A'), isFalse);
    });

    test('rifiuta caratteri non alfanumerici e valori troppo lunghi', () {
      expect(isValidLicensePlate('!!!'), isFalse);
      expect(isValidLicensePlate('AB_123'), isFalse);
      expect(isValidLicensePlate('1234567890123456'), isFalse);
    });
  });
}
