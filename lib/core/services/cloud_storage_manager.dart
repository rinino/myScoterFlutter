import 'dart:async';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

class CloudStorageManager {
  // Singleton
  static final CloudStorageManager shared = CloudStorageManager._internal();
  CloudStorageManager._internal();

  final FirebaseStorage _storage = FirebaseStorage.instance;

  /// Carica l'immagine e attende l'esito.
  ///
  /// Ritorna `true` solo quando il file è effettivamente su Storage: chi
  /// salva un documento può così evitare di mostrare un falso successo.
  Future<bool> uploadImage({required String fileName, required File localFile}) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return false;

    try {
      final storageRef = _storage.ref().child("images/$userId/$fileName");
      final metadata = SettableMetadata(contentType: "image/jpeg");

      await storageRef.putFile(localFile, metadata);
      debugPrint("ADR: ☁️ Immagine caricata con successo su Storage: $fileName");
      return true;
    } catch (e) {
      debugPrint("ADR: ❌ Errore caricamento Storage: $e");
      return false;
    }
  }

  // Carica l'immagine in background in modo silente (migrazioni e pulizie).
  void uploadImageSilently({required String fileName, required File localFile}) {
    unawaited(uploadImage(fileName: fileName, localFile: localFile));
  }

  /// Elimina l'immagine dal Cloud e attende l'esito.
  Future<bool> deleteImage({required String fileName}) async {
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return false;

    try {
      final storageRef = _storage.ref().child("images/$userId/$fileName");
      await storageRef.delete();
      debugPrint("ADR: 🗑️ Immagine eliminata dal Cloud: $fileName");
      return true;
    } catch (e) {
      debugPrint("ADR: ❌ Errore eliminazione Storage: $e");
      return false;
    }
  }

  // Elimina l'immagine vecchia dal Cloud in background
  void deleteImageSilently({required String fileName}) {
    unawaited(deleteImage(fileName: fileName));
  }
}
