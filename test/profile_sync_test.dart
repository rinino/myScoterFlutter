import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/features/profilo/utils/profile_sync.dart';

void main() {
  test('non tocca users quando il profilo Swift esiste già', () async {
    final writes = <String>[];
    var migrateCalls = 0;

    final sync = ProfileSync(
      read: (collection, uid) async =>
          collection == 'users' ? {'email': 'ios@example.com', 'nome': 'Adr'} : null,
      write: (collection, uid, data) async => writes.add(collection),
    );

    final migrated = await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {'email': 'fallback@example.com'},
      migratePhoto: (stored) async {
        migrateCalls++;
        return 'profile_avatar.jpg';
      },
    );

    expect(migrated, isFalse);
    expect(writes, isEmpty);
    expect(migrateCalls, 0);
  });

  test('copia il profilo legacy in users preservando i campi Swift', () async {
    final writes = <Map<String, dynamic>>[];
    final legacy = {
      'email': 'legacy@example.com',
      'nome': 'Adriano',
      'cognome': 'Abbruzzese',
      'nomeFotoProfilo': null,
      'provider': 'google',
      'dataRegistrazione': '2026-01-01',
    };

    final sync = ProfileSync(
      read: (collection, uid) async => collection == 'utenti' ? legacy : null,
      write: (collection, uid, data) async => writes.add(data),
    );

    final migrated = await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {'email': 'fallback@example.com'},
      migratePhoto: (stored) async => 'profile_avatar.jpg',
    );

    expect(migrated, isTrue);
    expect(writes, hasLength(1));
    expect(writes.single['email'], 'legacy@example.com');
    expect(writes.single['provider'], 'google');
    expect(writes.single['dataRegistrazione'], '2026-01-01');
  });

  test('crea users dal fallback Auth quando non esiste nulla', () async {
    final writes = <Map<String, dynamic>>[];

    final sync = ProfileSync(
      read: (collection, uid) async => null,
      write: (collection, uid, data) async => writes.add(data),
    );

    final migrated = await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {'email': 'nuovo@example.com', 'provider': 'email'},
      migratePhoto: (stored) async => null,
    );

    expect(migrated, isTrue);
    expect(writes.single['email'], 'nuovo@example.com');
    expect(writes.single['provider'], 'email');
  });

  test('migra la vecchia foto e salva il nome file in users', () async {
    final writes = <Map<String, dynamic>>[];

    final sync = ProfileSync(
      read: (collection, uid) async => collection == 'utenti'
          ? {'email': 'legacy@example.com', 'nomeFotoProfilo': 'https://firebasestorage.googleapis.com/profile.jpg'}
          : null,
      write: (collection, uid, data) async => writes.add(data),
    );

    final migrated = await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {},
      migratePhoto: (stored) async {
        expect(stored, startsWith('https://'));
        return 'profile_avatar.jpg';
      },
    );

    expect(migrated, isTrue);
    expect(writes.single['nomeFotoProfilo'], 'profile_avatar.jpg');
  });

  test('se la migrazione foto fallisce mantiene il vecchio riferimento', () async {
    final writes = <Map<String, dynamic>>[];
    const legacyUrl = 'https://firebasestorage.googleapis.com/profile.jpg';

    final sync = ProfileSync(
      read: (collection, uid) async =>
          collection == 'utenti' ? {'nomeFotoProfilo': legacyUrl} : null,
      write: (collection, uid, data) async => writes.add(data),
    );

    await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {},
      migratePhoto: (stored) async => null,
    );

    expect(writes.single['nomeFotoProfilo'], legacyUrl);
  });

  test('se la migrazione foto lancia un\'eccezione non blocca il profilo', () async {
    final writes = <Map<String, dynamic>>[];
    const legacyName = 'profile.jpg';

    final sync = ProfileSync(
      read: (collection, uid) async =>
          collection == 'utenti' ? {'nomeFotoProfilo': legacyName} : null,
      write: (collection, uid, data) async => writes.add(data),
    );

    final migrated = await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {},
      migratePhoto: (stored) async => throw Exception('storage offline'),
    );

    expect(migrated, isTrue);
    expect(writes.single['nomeFotoProfilo'], legacyName);
  });

  test('non rimigra una foto già nel formato avatar', () async {
    var migrateCalls = 0;

    final sync = ProfileSync(
      read: (collection, uid) async =>
          collection == 'utenti' ? {'nomeFotoProfilo': 'profile_avatar.jpg'} : null,
      write: (collection, uid, data) async {},
    );

    await sync.ensureUsersProfile(
      uid: 'u1',
      fallback: {},
      migratePhoto: (stored) async {
        migrateCalls++;
        return 'profile_avatar.jpg';
      },
    );

    expect(migrateCalls, 0);
  });
}
