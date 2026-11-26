import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:myscooter/features/documenti/models/documento.dart';
import 'package:myscooter/features/manutenzione/models/manutenzione.dart';
import 'package:myscooter/features/rifornimento/models/rifornimento.dart';
import 'package:myscooter/features/scooter/model/scooter.dart';

/// Lettura tollerante dei dati contenuti nei file di backup.
///
/// I backup più vecchi (SQLite, versioni 1-3) salvavano gli ID come numeri e
/// le date come epoch; le versioni successive usano stringhe e date ISO 8601.
/// Qui accettiamo entrambi i formati, così un file vecchio non fa fallire il
/// ripristino (come fa la versione Swift con `decodeTolerantID`).
class BackupCodec {
  const BackupCodec._();

  // ===========================================================================
  // LETTURA TOLLERANTE DEI VALORI
  // ===========================================================================

  static String? asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num) return value == value.roundToDouble() ? value.toInt().toString() : value.toString();
    return value.toString();
  }

  /// Come [asString], ma scarta le stringhe vuote (ID, riferimenti).
  static String? asId(dynamic value) {
    final str = asString(value)?.trim();
    return (str == null || str.isEmpty) ? null : str;
  }

  static int? asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final trimmed = value.trim();
      final parsed = int.tryParse(trimmed);
      if (parsed != null) return parsed;
      return double.tryParse(trimmed)?.toInt();
    }
    return null;
  }

  static double? asDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim().replaceAll(',', '.'));
    return null;
  }

  static bool asBool(dynamic value, {bool fallback = false}) {
    if (value == null) return fallback;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      switch (value.trim().toLowerCase()) {
        case 'true':
        case '1':
        case 'yes':
        case 'si':
          return true;
        case 'false':
        case '0':
        case 'no':
          return false;
      }
    }
    return fallback;
  }

  /// Accetta date ISO 8601, [DateTime], [Timestamp] e epoch (secondi o millisecondi).
  static DateTime? asDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is Timestamp) return value.toDate();
    if (value is num) return _dateFromEpoch(value);
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) return parsed;
      final asNumber = num.tryParse(trimmed);
      return asNumber == null ? null : _dateFromEpoch(asNumber);
    }
    return null;
  }

  /// I vecchi backup SQLite usavano i millisecondi, quelli Swift i secondi.
  static DateTime _dateFromEpoch(num value) {
    const secondsThreshold = 100000000000; // ~anno 5138 in secondi
    final millis = value.abs() < secondsThreshold ? (value * 1000).round() : value.round();
    return DateTime.fromMillisecondsSinceEpoch(millis);
  }

  static Map<String, dynamic> asMap(dynamic value) {
    if (value is Map) {
      return value.map((key, val) => MapEntry(key.toString(), val));
    }
    return <String, dynamic>{};
  }

  static List<Map<String, dynamic>> asListOfMaps(dynamic value) {
    if (value is! List) return const [];
    return value.whereType<Map>().map(asMap).toList();
  }

  // ===========================================================================
  // CONVERSIONE NEI MODELLI REALI DELL'APP
  // ===========================================================================

  static Scooter scooter(Map<String, dynamic> map, String userId) {
    return Scooter(
      id: asId(map['id']),
      userId: userId,
      marca: asString(map['marca']) ?? 'Sconosciuta',
      modello: asString(map['modello']) ?? 'Sconosciuto',
      cilindrata: asInt(map['cilindrata']) ?? 0,
      targa: asString(map['targa']) ?? '',
      anno: asInt(map['anno']) ?? 2000,
      miscelatore: asBool(map['miscelatore']),
      // Il campo si chiamava imgPath prima dell'allineamento a Swift
      imgName: asString(map['imgName']) ?? asString(map['imgPath']),
    );
  }

  static Rifornimento rifornimento(Map<String, dynamic> map, String userId) {
    return Rifornimento(
      id: asId(map['id']),
      userId: userId,
      idScooter: asId(map['idScooter']) ?? asId(map['scooterId']) ?? '',
      dataRifornimento: asDate(map['dataRifornimento']) ?? DateTime.now(),
      kmAttuali: asDouble(map['kmAttuali']) ?? 0,
      litriBenzina: asDouble(map['litriBenzina']) ?? 0,
      litriOlio: asDouble(map['litriOlio']),
      percentualeOlio: asDouble(map['percentualeOlio']),
      kmPercorsi: asDouble(map['kmPercorsi']) ?? 0,
      mediaConsumo: asDouble(map['mediaConsumo']),
      costo: asDouble(map['costo']),
      note: asString(map['note']),
      latitudine: asDouble(map['latitudine']),
      longitudine: asDouble(map['longitudine']),
    );
  }

  static Manutenzione manutenzione(Map<String, dynamic> map, String userId) {
    return Manutenzione(
      id: asId(map['id']),
      userId: userId,
      scooterId: asId(map['scooterId']) ?? asId(map['idScooter']) ?? '',
      data: asDate(map['data']) ?? DateTime.now(),
      km: asDouble(map['km']) ?? 0,
      categoria: Manutenzione.parseCategoria(asString(map['categoria'])),
      categoriaCustom: asString(map['categoriaCustom']),
      titolo: asString(map['titolo']) ?? 'Manutenzione',
      costo: asDouble(map['costo']),
      note: asString(map['note']),
      nomeFoto: asString(map['nomeFoto']),
    );
  }

  static Documento documento(Map<String, dynamic> map, String userId) {
    return Documento(
      id: asId(map['id']),
      userId: userId,
      scooterId: asId(map['scooterId']) ?? asId(map['idScooter']) ?? '',
      tipo: tipoDocumento(asString(map['tipo'])),
      tipoCustom: asString(map['tipoCustom']),
      dataScadenza: asDate(map['dataScadenza']),
      note: asString(map['note']),
      nomeFoto: asString(map['nomeFoto']),
    );
  }

  /// Le vecchie versioni salvavano le etichette localizzate ("Certificato
  /// Storico"); oggi salviamo il nome dell'enum. Tutto ciò che non riconosciamo
  /// finisce su "altro", come in Swift.
  static TipoDocumento tipoDocumento(String? rawValue) {
    final raw = (rawValue ?? '').trim().toLowerCase();
    for (final tipo in TipoDocumento.values) {
      if (tipo.name.toLowerCase() == raw) return tipo;
    }
    return TipoDocumento.altro;
  }
}
