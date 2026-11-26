import 'dart:io';

import 'package:path/path.dart' as p;

import 'photo_uploader.dart';

enum PhotoSaveStatus { success, uploadFailed, saveFailed }

class PhotoSaveOutcome {
  const PhotoSaveOutcome(this.status, {this.imageName});

  final PhotoSaveStatus status;
  final String? imageName;

  bool get isSuccess => status == PhotoSaveStatus.success;
}

/// Salva un record che può avere una foto, senza mai perdere quella vecchia
/// prima che il nuovo dato sia stato scritto davvero.
///
/// Ordine delle operazioni:
/// 1. carica la nuova foto (se presente) e attende l'esito;
/// 2. salva il record con il nome della foto definitivo;
/// 3. solo dopo un salvataggio riuscito elimina la vecchia foto;
/// 4. se il salvataggio fallisce elimina solo la nuova foto orfana.
class PhotoUpdateSaver {
  const PhotoUpdateSaver({required this.upload, required this.deleteRemote});

  final ImageUploadCallback upload;
  final Future<void> Function(String fileName) deleteRemote;

  Future<PhotoSaveOutcome> save({
    required String prefix,
    required File? newImageFile,
    required String? keepImageName,
    required String? existingImageName,
    required String appDirPath,
    required Future<bool> Function(String? imageName) persist,
    DateTime? now,
  }) async {
    String? finalName = keepImageName;
    var uploadedNew = false;

    if (newImageFile != null) {
      final uploaded = await PhotoUploader(prefix: prefix, upload: upload).upload(
        newImageFile: newImageFile,
        appDirPath: appDirPath,
        now: now,
      );
      if (uploaded == null) {
        return const PhotoSaveOutcome(PhotoSaveStatus.uploadFailed);
      }
      finalName = uploaded;
      uploadedNew = true;
    }

    bool saved;
    try {
      saved = await persist(finalName);
    } catch (_) {
      saved = false;
    }

    if (!saved) {
      // Il record non è stato aggiornato: la vecchia foto resta quella valida,
      // quindi va rimossa solo l'eventuale nuova copia mai referenziata.
      if (uploadedNew && finalName != existingImageName) {
        await _deleteBoth(appDirPath, finalName!);
      }
      return PhotoSaveOutcome(PhotoSaveStatus.saveFailed, imageName: finalName);
    }

    // Il record ora punta al nuovo nome: la vecchia foto è finalmente orfana.
    if (existingImageName != null && existingImageName != finalName) {
      await _deleteBoth(appDirPath, existingImageName);
    }

    return PhotoSaveOutcome(PhotoSaveStatus.success, imageName: finalName);
  }

  Future<void> _deleteBoth(String appDirPath, String fileName) async {
    final baseName = p.basename(fileName);
    try {
      final file = File(p.join(appDirPath, baseName));
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Pulizia locale best-effort.
    }
    try {
      await deleteRemote(baseName);
    } catch (_) {
      // Pulizia cloud best-effort: non deve cambiare l'esito del salvataggio.
    }
  }
}
