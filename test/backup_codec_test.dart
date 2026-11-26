import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/core/database/backup_codec.dart';
import 'package:myscooter/features/documenti/models/documento.dart';
import 'package:myscooter/features/manutenzione/models/manutenzione.dart';

void main() {
  group('Lettura tollerante dei valori', () {
    test('gli ID numerici della vecchia SQLite diventano stringhe', () {
      expect(BackupCodec.asId(42), '42');
      expect(BackupCodec.asId(42.0), '42');
      expect(BackupCodec.asId('abc123'), 'abc123');
      expect(BackupCodec.asId(''), isNull);
      expect(BackupCodec.asId(null), isNull);
    });

    test('numeri, stringhe e booleani vengono convertiti', () {
      expect(BackupCodec.asInt('7'), 7);
      expect(BackupCodec.asInt(7.9), 7);
      expect(BackupCodec.asInt('non un numero'), isNull);
      expect(BackupCodec.asDouble('1,5'), 1.5);
      expect(BackupCodec.asDouble(2), 2.0);
      expect(BackupCodec.asBool(1), isTrue);
      expect(BackupCodec.asBool('true'), isTrue);
      expect(BackupCodec.asBool(0), isFalse);
      expect(BackupCodec.asBool(null), isFalse);
    });

    test('le date ISO 8601 e gli epoch sono entrambi accettati', () {
      expect(
        BackupCodec.asDate('2024-05-01T10:30:00.000Z'),
        DateTime.utc(2024, 5, 1, 10, 30),
      );
      // Millisecondi (vecchi backup SQLite)
      expect(
        BackupCodec.asDate(1600000000000),
        DateTime.fromMillisecondsSinceEpoch(1600000000000),
      );
      // Secondi (TimeInterval dei backup Swift)
      expect(
        BackupCodec.asDate(1600000000),
        DateTime.fromMillisecondsSinceEpoch(1600000000000),
      );
      // Timestamp di Firestore
      final ts = Timestamp.fromDate(DateTime.utc(2023, 1, 2));
      expect(BackupCodec.asDate(ts)!.millisecondsSinceEpoch,
          DateTime.utc(2023, 1, 2).millisecondsSinceEpoch);
      expect(BackupCodec.asDate(null), isNull);
      expect(BackupCodec.asDate('data rotta'), isNull);
    });

    test('liste e mappe malformate non fanno esplodere nulla', () {
      expect(BackupCodec.asListOfMaps(null), isEmpty);
      expect(BackupCodec.asListOfMaps('stringa'), isEmpty);
      expect(BackupCodec.asListOfMaps([{'a': 1}, 'spazzatura', null]), hasLength(1));
      expect(BackupCodec.asMap(null), isEmpty);
    });
  });

  group('Conversione nei modelli', () {
    test('scooter con ID numerico e vecchio campo imgPath', () {
      final scooter = BackupCodec.scooter({
        'id': 3,
        'marca': 'Piaggio',
        'modello': 'Vespa',
        'cilindrata': '125',
        'targa': 'AB123CD',
        'anno': 1998,
        'miscelatore': 1,
        'imgPath': '/vecchio/percorso/foto.jpg',
      }, 'utente-1');

      expect(scooter.id, '3');
      expect(scooter.userId, 'utente-1');
      expect(scooter.cilindrata, 125);
      expect(scooter.miscelatore, isTrue);
      expect(scooter.imgName, '/vecchio/percorso/foto.jpg');
    });

    test('scooter senza campi obbligatori usa i valori di default', () {
      final scooter = BackupCodec.scooter({'id': 'x'}, 'utente-1');

      expect(scooter.marca, 'Sconosciuta');
      expect(scooter.modello, 'Sconosciuto');
      expect(scooter.cilindrata, 0);
      expect(scooter.anno, 2000);
    });

    test('rifornimento con data epoch e riferimento alla scooter come numero', () {
      final rifornimento = BackupCodec.rifornimento({
        'id': 9,
        'idScooter': 3,
        'dataRifornimento': 1600000000000,
        'kmAttuali': '1200',
        'litriBenzina': 5,
        'kmPercorsi': 100,
      }, 'utente-1');

      expect(rifornimento.id, '9');
      expect(rifornimento.idScooter, '3');
      expect(rifornimento.dataRifornimento, DateTime.fromMillisecondsSinceEpoch(1600000000000));
      expect(rifornimento.kmAttuali, 1200);
      expect(rifornimento.litriBenzina, 5.0);
    });

    test('le categorie iOS vengono riconosciute, le sconosciute finiscono su altro', () {
      expect(Manutenzione.parseCategoria('Trasmissione/cavi'), CategoriaManutenzione.trasmissione);
      expect(Manutenzione.parseCategoria('impianto_elettrico'), CategoriaManutenzione.accensione);
      expect(Manutenzione.parseCategoria('gomme'), CategoriaManutenzione.freniGomme);
      expect(Manutenzione.parseCategoria('olioCambio'), CategoriaManutenzione.olioCambio);
      expect(Manutenzione.parseCategoria('inventata'), CategoriaManutenzione.altro);
      expect(Manutenzione.parseCategoria(null), CategoriaManutenzione.altro);
    });

    test('manutenzione con riferimento al vecchio campo idScooter', () {
      final manutenzione = BackupCodec.manutenzione({
        'idScooter': 3,
        'titolo': 'Cambio olio',
        'categoria': 'motore',
        'data': '2024-05-01T10:30:00.000Z',
        'km': '12500',
      }, 'utente-1');

      expect(manutenzione.scooterId, '3');
      expect(manutenzione.categoria, CategoriaManutenzione.motore);
      expect(manutenzione.km, 12500);
      expect(manutenzione.data, DateTime.utc(2024, 5, 1, 10, 30));
    });

    test('documento con tipo localizzato e dataScadenza mancante', () {
      final documento = BackupCodec.documento({
        'id': 'doc-1',
        'scooterId': 'sc-1',
        'tipo': 'Assicurazione',
      }, 'utente-1');

      expect(documento.tipo, TipoDocumento.assicurazione);
      expect(documento.dataScadenza, isNull);

      final sconosciuto = BackupCodec.documento({'tipo': 'Certificato Storico'}, 'utente-1');
      expect(sconosciuto.tipo, TipoDocumento.altro);
    });
  });
}
