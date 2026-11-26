import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/features/profilo/utils/profile_photo_saver.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late File picked;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('profile_photo_saver_test_');
    picked = File(p.join(tempDir.path, 'picked.jpg'));
    await picked.writeAsBytes([4, 5, 6]);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('con nuova foto carica l\'avatar e salva il nome file', () async {
    final written = <String, List<int>>{};
    File? uploaded;

    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async {
        uploaded = file;
        return true;
      },
      migrateLegacy: (stored) async => 'profile_avatar.jpg',
      writeLocal: (fileName, bytes) async => written[fileName] = bytes,
    );

    final result = await saver.resolve(newImageFile: picked, storedPhoto: null);

    expect(result.ok, isTrue);
    expect(result.photoValue, 'profile_avatar.jpg');
    expect(uploaded?.path, picked.path);
    expect(written['profile_avatar.jpg'], [4, 5, 6]);
  });

  test('se l\'upload della nuova foto fallisce non salva nulla', () async {
    var localWrites = 0;

    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => false,
      migrateLegacy: (stored) async => 'profile_avatar.jpg',
      writeLocal: (fileName, bytes) async => localWrites++,
    );

    final result = await saver.resolve(newImageFile: picked, storedPhoto: 'profile_avatar.jpg');

    expect(result.ok, isFalse);
    expect(localWrites, 0);
  });

  test('se l\'upload lancia un\'eccezione non salva nulla', () async {
    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => throw const SocketException('rete assente'),
      migrateLegacy: (stored) async => 'profile_avatar.jpg',
      writeLocal: (fileName, bytes) async {},
    );

    final result = await saver.resolve(newImageFile: picked, storedPhoto: null);

    expect(result.ok, isFalse);
  });

  test('la copia locale fallita non annulla il salvataggio cloud', () async {
    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => true,
      migrateLegacy: (stored) async => 'profile_avatar.jpg',
      writeLocal: (fileName, bytes) async => throw const FileSystemException('disco pieno'),
    );

    final result = await saver.resolve(newImageFile: picked, storedPhoto: null);

    expect(result.ok, isTrue);
    expect(result.photoValue, 'profile_avatar.jpg');
  });

  test('senza nuova foto mantiene il nome avatar già allineato', () async {
    var migrateCalls = 0;

    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => true,
      migrateLegacy: (stored) async {
        migrateCalls++;
        return 'profile_avatar.jpg';
      },
      writeLocal: (fileName, bytes) async {},
    );

    final result = await saver.resolve(newImageFile: null, storedPhoto: 'profile_avatar.jpg');

    expect(result.ok, isTrue);
    expect(result.photoValue, 'profile_avatar.jpg');
    expect(migrateCalls, 0);
  });

  test('senza nuova foto migra il vecchio riferimento al nome avatar', () async {
    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => true,
      migrateLegacy: (stored) async {
        expect(stored, 'profile.jpg');
        return 'profile_avatar.jpg';
      },
      writeLocal: (fileName, bytes) async {},
    );

    final result = await saver.resolve(newImageFile: null, storedPhoto: 'profile.jpg');

    expect(result.ok, isTrue);
    expect(result.photoValue, 'profile_avatar.jpg');
  });

  test('se la migrazione fallisce conserva il vecchio riferimento', () async {
    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => true,
      migrateLegacy: (stored) async => null,
      writeLocal: (fileName, bytes) async {},
    );

    final result = await saver.resolve(newImageFile: null, storedPhoto: 'profile.jpg');

    expect(result.ok, isTrue);
    expect(result.photoValue, 'profile.jpg');
  });

  test('senza foto restituisce null senza chiamare la migrazione', () async {
    var migrateCalls = 0;

    final saver = ProfilePhotoSaver(
      uploadAvatar: (file) async => true,
      migrateLegacy: (stored) async {
        migrateCalls++;
        return 'profile_avatar.jpg';
      },
      writeLocal: (fileName, bytes) async {},
    );

    final result = await saver.resolve(newImageFile: null, storedPhoto: null);

    expect(result.ok, isTrue);
    expect(result.photoValue, isNull);
    expect(migrateCalls, 0);
  });
}
