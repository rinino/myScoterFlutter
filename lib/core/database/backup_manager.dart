import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:myscooter/core/database/backup_codec.dart';
import 'package:myscooter/core/notifications/notification_service.dart';
import 'package:myscooter/core/services/local_image_cache.dart';
import 'package:myscooter/features/documenti/models/documento.dart';
import 'package:myscooter/l10n/app_localizations.dart';

class BackupManager {
  static final FirebaseFirestore db = FirebaseFirestore.instance;
  static final FirebaseStorage storage = FirebaseStorage.instance;
  static String? get currentUserId => FirebaseAuth.instance.currentUser?.uid;

  /// Versione del formato del file di backup (allineata alla versione Swift).
  static const int backupVersion = 5;

  // =========================================================================
  // 1. ESPORTAZIONE
  // =========================================================================
  static Future<void> exportBackup(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final userId = currentUserId;
    if (userId == null) throw Exception("Utente non autenticato");

    final scootersSnap = await db.collection("scooters").where("userId", isEqualTo: userId).get();
    final scooters = scootersSnap.docs.map((d) => d.data()..['id'] = d.id).toList();

    final rifSnap = await db.collection("rifornimenti").where("userId", isEqualTo: userId).get();
    final rifornimenti = rifSnap.docs.map((d) => d.data()..['id'] = d.id).toList();

    final manSnap = await db.collection("manutenzioni").where("userId", isEqualTo: userId).get();
    final manutenzioni = manSnap.docs.map((d) => d.data()..['id'] = d.id).toList();

    final docSnap = await db.collection("documenti").where("userId", isEqualTo: userId).get();
    final documenti = docSnap.docs.map((d) => d.data()..['id'] = d.id).toList();

    Map<String, String> imagesData = {};
    final docsDir = await getApplicationDocumentsDirectory();

    Future<void> addImage(dynamic imgName) async {
      if (imgName is! String || imgName.isEmpty || imgName.startsWith('http')) return;
      final fileName = p.basename(imgName);
      final f = File(p.join(docsDir.path, fileName));
      if (await f.exists()) {
        imagesData[fileName] = base64Encode(await f.readAsBytes());
      }
    }

    for (var s in scooters) { await addImage(s['imgName']); }
    for (var m in manutenzioni) { await addImage(m['nomeFoto']); }
    for (var d in documenti) { await addImage(d['nomeFoto']); }

    final backupMap = {
      'version': backupVersion,
      'scooters': scooters,
      'rifornimenti': rifornimenti,
      'manutenzioni': manutenzioni,
      'documenti': documenti,
      'images': imagesData,
    };

    // jsonEncode non conosce i Timestamp di Firestore: li convertiamo in ISO 8601
    // (come fa la versione Swift con `.iso8601`).
    final jsonString = jsonEncode(_toJsonSafe(backupMap));
    final jsonBytes = utf8.encode(jsonString);
    var archive = Archive();
    // La dimensione deve essere in BYTE: con jsonString.length i backup con
    // accenti/emoji risultavano troncati.
    archive.addFile(ArchiveFile('backup.json', jsonBytes.length, jsonBytes));
    final zipData = ZipEncoder().encode(archive);

    final formatter = DateFormat('yyyyMMdd_HHmm');
    final dateString = formatter.format(DateTime.now());
    // Cartella temporanea come in Swift: il file serve solo per la condivisione
    // e non deve restare per sempre nella cartella documenti dell'app.
    final tempDir = await getTemporaryDirectory();
    final zipPath = p.join(tempDir.path, 'MyScooter_CloudBackup_$dateString.scooterbackup');

    await File(zipPath).writeAsBytes(zipData);
    final xFile = XFile(zipPath, mimeType: 'application/octet-stream');
    await SharePlus.instance.share(ShareParams(files: [xFile], subject: l10n.backupShareSubject, text: l10n.backupShareText));
  }

  static dynamic _toJsonSafe(dynamic value) {
    if (value is Timestamp) return value.toDate().toIso8601String();
    if (value is DateTime) return value.toIso8601String();
    if (value is Map) {
      return value.map((key, val) => MapEntry(key.toString(), _toJsonSafe(val)));
    }
    if (value is Iterable) return value.map(_toJsonSafe).toList();
    return value;
  }

  /// Legge il contenuto di un file di backup.
  ///
  /// Accetta lo ZIP prodotto da questa app e anche il JSON puro (formato che
  /// l'app iOS sa già leggere). I file compressi con LZFSE da iOS non sono
  /// leggibili da Dart: in quel caso restituisce null.
  static String? _readBackupJson(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      for (final file in archive) {
        if (file.name == 'backup.json') {
          return utf8.decode(file.content as List<int>);
        }
      }
    } catch (_) {
      // Non è uno ZIP: proviamo a leggerlo come JSON puro
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return null;
    }
  }

  // =========================================================================
  // 2. RIPRISTINO
  // =========================================================================
  /// [l10n] serve solo per riprogrammare le notifiche dei documenti ripristinati.
  static Future<bool> importBackup({AppLocalizations? l10n}) async {
    final userId = currentUserId;
    if (userId == null) return false;

    FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.single.path == null) return false;

    final bytes = await File(result.files.single.path!).readAsBytes();
    final jsonString = _readBackupJson(bytes);
    if (jsonString == null) return false;

    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonString);
    } on FormatException {
      return false; // File corrotto o non riconoscibile
    }
    final map = BackupCodec.asMap(decoded);

    // =========================================================
    // FASE A: WIPE DEL DATABASE ESISTENTE (Tramite Batch)
    // =========================================================
    WriteBatch wipeBatch = db.batch();
    int wipeCount = 0;

    Future<void> commitWipeIfNeed() async {
      wipeCount++;
      if (wipeCount >= 490) { // Limite massimo di Firestore per singolo batch
        await wipeBatch.commit();
        wipeBatch = db.batch();
        wipeCount = 0;
      }
    }

    final collections = ["scooters", "rifornimenti", "manutenzioni", "documenti"];
    for (var coll in collections) {
      // Purtroppo per cancellare dobbiamo leggere i doc ID. È l'unica via su Firebase.
      final snap = await db.collection(coll).where("userId", isEqualTo: userId).get();
      for (var doc in snap.docs) {
        final data = doc.data();
        final fileNameRaw = data["nomeFoto"] as String? ?? data["imgName"] as String?;

        // Cancellazione Immagini Vecchie in BACKGROUND (fire-and-forget, non blocca l'app)
        if (fileNameRaw != null && !fileNameRaw.startsWith('http')) {
          final fileName = p.basename(fileNameRaw);
          storage.ref("images/$userId/$fileName").delete().catchError((_) {});
        }

        // Accoda la cancellazione del documento al Batch
        wipeBatch.delete(doc.reference);
        await commitWipeIfNeed();
      }
    }
    // Eseguiamo il rimanente del batch di wipe
    if (wipeCount > 0) {
      await wipeBatch.commit();
    }

    // =========================================================
    // FASE B: INSERIMENTO DEI DATI DEL BACKUP (Tramite Batch)
    // =========================================================
    WriteBatch insertBatch = db.batch();
    int insertCount = 0;

    Future<void> commitInsertIfNeed() async {
      insertCount++;
      if (insertCount >= 490) {
        await insertBatch.commit();
        insertBatch = db.batch();
        insertCount = 0;
      }
    }

    Future<void> insert(String collection, String? id, Map<String, dynamic> data) async {
      final docId = id ?? db.collection(collection).doc().id;
      insertBatch.set(db.collection(collection).doc(docId), data);
      await commitInsertIfNeed();
    }

    // Ogni record viene ricostruito con i modelli reali: i backup vecchi
    // (ID numerici, date epoch, enum localizzati) non fanno più fallire nulla.
    for (var raw in BackupCodec.asListOfMaps(map['scooters'])) {
      final scooter = BackupCodec.scooter(raw, userId);
      await insert('scooters', scooter.id, scooter.toMap());
    }

    for (var raw in BackupCodec.asListOfMaps(map['rifornimenti'])) {
      final rifornimento = BackupCodec.rifornimento(raw, userId);
      await insert('rifornimenti', rifornimento.id, rifornimento.toMap());
    }

    for (var raw in BackupCodec.asListOfMaps(map['manutenzioni'])) {
      final manutenzione = BackupCodec.manutenzione(raw, userId);
      await insert('manutenzioni', manutenzione.id, manutenzione.toMap());
    }

    final documentiRipristinati = <Documento>[];
    for (var raw in BackupCodec.asListOfMaps(map['documenti'])) {
      final documento = BackupCodec.documento(raw, userId);
      await insert('documenti', documento.id, documento.toMap());
      documentiRipristinati.add(documento);
    }

    // Eseguiamo il rimanente del batch di inserimento in un solo colpo di rete!
    if (insertCount > 0) {
      await insertBatch.commit();
    }

    // Riprogrammiamo subito i promemoria dei documenti ripristinati
    if (l10n != null) {
      for (final documento in documentiRipristinati) {
        await NotificationService().scheduleDocumentNotifications(documento, l10n);
      }
    }

    // =========================================================
    // FASE C: RIPRISTINO DELLE IMMAGINI (File System + Storage)
    // =========================================================
    final docsDir = await getApplicationDocumentsDirectory();
    final imagesMap = BackupCodec.asMap(map['images']);

    for (var entry in imagesMap.entries) {
      final base64Value = entry.value;
      if (base64Value is! String || base64Value.isEmpty) continue;

      Uint8List imgData;
      try {
        imgData = base64Decode(base64Value);
      } catch (e) {
        debugPrint("ADR: Immagine non valida nel backup (${entry.key}): $e");
        continue;
      }

      // 1. Salviamo in locale (immediato per la UI)
      final localFile = File(p.join(docsDir.path, entry.key));
      await localFile.writeAsBytes(imgData);

      // 2. Carichiamo sul Cloud Storage in BACKGROUND (non blocchiamo il caricamento UI)
      final storageRef = storage.ref().child("images/$userId/${entry.key}");
      final metadata = SettableMetadata(contentType: "image/jpeg");
      // Fire and forget: caricamento in background, l'errore non blocca il ripristino
      storageRef.putData(imgData, metadata).then<void>(
        (_) {},
        onError: (Object e, StackTrace s) => debugPrint("ADR: Errore upload immagine ${entry.key}: $e"),
      );
    }

    // I file sono nuovi: buttiamo via i future in cache della versione precedente
    LocalImageCache.shared.clearMemoryCache();

    return true; // Il ripristino è completato, la UI si sblocca subito!
  }
}
