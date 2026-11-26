import 'profile_constants.dart';

typedef ProfileDocReader = Future<Map<String, dynamic>?> Function(
  String collection,
  String uid,
);
typedef ProfileDocWriter = Future<void> Function(
  String collection,
  String uid,
  Map<String, dynamic> data,
);

/// Allinea il profilo Flutter alla versione Swift usando la collezione `users`.
///
/// Il documento `users/<uid>` è la fonte di verità: se esiste non viene mai
/// sovrascritto. Se manca, viene creato copiando il vecchio profilo `utenti`
/// oppure i dati Auth di fallback. La foto profilo viene migrata, quando
/// possibile, al nome file fisso `profile_avatar.jpg`.
class ProfileSync {
  const ProfileSync({required this.read, required this.write});

  final ProfileDocReader read;
  final ProfileDocWriter write;

  /// Ritorna `true` se ha creato `users`, `false` se esisteva già.
  Future<bool> ensureUsersProfile({
    required String uid,
    required Map<String, dynamic> fallback,
    required Future<String?> Function(String storedPhoto) migratePhoto,
  }) async {
    final users = await read('users', uid);
    if (users != null) return false;

    final legacy = await read('utenti', uid);
    final data = Map<String, dynamic>.from(legacy ?? fallback);

    final stored = data['nomeFotoProfilo'];
    if (stored is String && stored.isNotEmpty && stored != profilePhotoFileName) {
      String? migrated;
      try {
        migrated = await migratePhoto(stored);
      } catch (_) {
        // Una migrazione foto fallita non deve impedire la creazione del profilo.
      }
      if (migrated != null) data['nomeFotoProfilo'] = migrated;
    }

    await write('users', uid, data);
    return true;
  }
}
