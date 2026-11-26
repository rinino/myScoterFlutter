import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/core/services/image_decode_size.dart';

void main() {
  group('decodeImageCacheSize', () {
    test('ignora la larghezza infinita usata per occupare lo spazio', () {
      expect(decodeImageCacheSize(double.infinity, 2.75), isNull);
    });

    test('ignora dimensioni nulle, NaN o non positive', () {
      expect(decodeImageCacheSize(null, 2.75), isNull);
      expect(decodeImageCacheSize(double.nan, 2.75), isNull);
      expect(decodeImageCacheSize(0, 2.75), isNull);
      expect(decodeImageCacheSize(-10, 2.75), isNull);
    });

    test('ignora un devicePixelRatio non valido', () {
      expect(decodeImageCacheSize(120, 0), isNull);
      expect(decodeImageCacheSize(120, double.infinity), isNull);
    });

    test('converte i pixel logici in pixel fisici', () {
      expect(decodeImageCacheSize(200, 2.75), 550);
      expect(decodeImageCacheSize(60, 3), 180);
    });
  });
}
