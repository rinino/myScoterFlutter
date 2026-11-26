import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/features/scooter/model/scooter.dart';
import 'package:myscooter/features/scooter/utils/scooter_update_helper.dart';

Scooter _scooter() => Scooter(
      id: 'ILae242FdvQlaoNZDGJT',
      userId: 'uid-1',
      marca: 'Piaggio',
      modello: 'Vespa PX Arcobaleno',
      cilindrata: 125,
      targa: 'LU091844',
      anno: 1985,
      miscelatore: true,
      imgName: 'scooter_1795639863391.jpg',
    );

void main() {
  test('restituisce true quando il repository aggiorna correttamente', () async {
    final scooter = _scooter();
    final result = await tryUpdateScooter(
      update: (s) async {
        expect(identical(s, scooter), isTrue);
        return true;
      },
      scooter: scooter,
    );

    expect(result, isTrue);
  });

  test('restituisce false quando il repository fallisce (niente falso successo)', () async {
    final result = await tryUpdateScooter(update: (_) async => false, scooter: _scooter());

    expect(result, isFalse);
  });

  test('restituisce false quando il repository lancia un\'eccezione', () async {
    final result = await tryUpdateScooter(
      update: (_) async => throw Exception('firestore non disponibile'),
      scooter: _scooter(),
    );

    expect(result, isFalse);
  });
}
