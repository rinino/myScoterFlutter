import 'dart:io';

import 'profile_constants.dart';

typedef ProfilePhotoUpload = Future<bool> Function(File pickedFile);
typedef LegacyPhotoMigration = Future<String?> Function(String storedPhoto);
typedef ProfileLocalWriter = Future<void> Function(String fileName, List<int> bytes);

class ProfilePhotoResult {
  const ProfilePhotoResult({required this.ok, this.photoValue});

  /// `false` quando la nuova foto non è stata caricata: il profilo non va salvato.
  final bool ok;

  /// Valore da scrivere in `nomeFotoProfilo`.
  final String? photoValue;
}

/// Decide cosa mettere in `nomeFotoProfilo` senza perdere la foto esistente.
///
/// Con una nuova foto: prima carica su Storage e solo dopo scrive la copia
/// locale (il file ha un nome fisso, quindi non va sovrascritto prima di
/// sapere che l'upload è riuscito).
/// Senza nuova foto: converte il vecchio riferimento (`profile.jpg` o URL) in
/// `profile_avatar.jpg`; se la conversione fallisce mantiene il vecchio valore,
/// così Android continua a mostrare la foto.
class ProfilePhotoSaver {
  const ProfilePhotoSaver({
    required this.uploadAvatar,
    required this.migrateLegacy,
    required this.writeLocal,
  });

  final ProfilePhotoUpload uploadAvatar;
  final LegacyPhotoMigration migrateLegacy;
  final ProfileLocalWriter writeLocal;

  Future<ProfilePhotoResult> resolve({
    required File? newImageFile,
    required String? storedPhoto,
  }) async {
    if (newImageFile != null) {
      bool uploaded;
      try {
        uploaded = await uploadAvatar(newImageFile);
      } catch (_) {
        uploaded = false;
      }
      if (!uploaded) return const ProfilePhotoResult(ok: false);

      try {
        await writeLocal(profilePhotoFileName, await newImageFile.readAsBytes());
      } catch (_) {
        // La copia locale è un'ottimizzazione: il dato su Storage è già salvato.
      }
      return const ProfilePhotoResult(ok: true, photoValue: profilePhotoFileName);
    }

    if (storedPhoto == null || storedPhoto.isEmpty) {
      return const ProfilePhotoResult(ok: true);
    }
    if (storedPhoto == profilePhotoFileName) {
      return const ProfilePhotoResult(ok: true, photoValue: profilePhotoFileName);
    }

    String? migrated;
    try {
      migrated = await migrateLegacy(storedPhoto);
    } catch (_) {
      migrated = null;
    }
    return ProfilePhotoResult(ok: true, photoValue: migrated ?? storedPhoto);
  }
}
