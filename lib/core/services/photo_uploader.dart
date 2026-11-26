import 'dart:io';

import 'package:path/path.dart' as p;

typedef ImageUploadCallback = Future<bool> Function({
  required String fileName,
  required File localFile,
});

/// Copia la foto scelta nella cartella dell'app e attende il caricamento su
/// Firebase Storage.
///
/// Il prefisso distingue le foto dei diversi tipi di dato (`scooter_`, `doc_`,
/// `maint_`) mantenendo lo stesso schema di nomi usato dalla versione Swift.
///
/// Ritorna il nome del file salvato solo se l'upload è andato a buon fine;
/// in caso di errore ritorna `null` e rimuove la copia locale, così il
/// documento esistente e la sua foto restano intatti.
class PhotoUploader {
  const PhotoUploader({required this.prefix, required ImageUploadCallback upload})
      : _upload = upload;

  final String prefix;
  final ImageUploadCallback _upload;

  Future<String?> upload({
    required File newImageFile,
    required String appDirPath,
    DateTime? now,
  }) async {
    final fileName =
        '${prefix}_${(now ?? DateTime.now()).millisecondsSinceEpoch}${p.extension(newImageFile.path)}';

    File? saved;
    try {
      saved = await newImageFile.copy(p.join(appDirPath, fileName));
      final uploaded = await _upload(fileName: fileName, localFile: saved);
      if (!uploaded) {
        await _deleteQuietly(saved);
        return null;
      }
      return fileName;
    } catch (_) {
      if (saved != null) await _deleteQuietly(saved);
      return null;
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // La pulizia è best-effort: non deve mai mascherare l'esito dell'upload.
    }
  }
}
