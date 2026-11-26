import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/core/services/photo_update_saver.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late File newPhoto;
  late File oldPhoto;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('photo_update_saver_test_');
    newPhoto = File(p.join(tempDir.path, 'nuova.jpg'));
    await newPhoto.writeAsBytes([7, 7, 7]);
    oldPhoto = File(p.join(tempDir.path, 'doc_old.jpg'));
    await oldPhoto.writeAsBytes([1, 1, 1]);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  PhotoUpdateSaver saver({bool uploadOk = true, List<String>? deleted}) => PhotoUpdateSaver(
        upload: ({required fileName, required localFile}) async => uploadOk,
        deleteRemote: (fileName) async => deleted?.add(fileName),
      );

  test('senza nuova foto salva il nome esistente e non cancella nulla', () async {
    final deleted = <String>[];
    final result = await saver(deleted: deleted).save(
      prefix: 'doc',
      newImageFile: null,
      keepImageName: 'doc_old.jpg',
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async {
        expect(imageName, 'doc_old.jpg');
        return true;
      },
    );

    expect(result.status, PhotoSaveStatus.success);
    expect(result.imageName, 'doc_old.jpg');
    expect(deleted, isEmpty);
    expect(await oldPhoto.exists(), isTrue);
  });

  test('con nuova foto salva la nuova e cancella la vecchia solo dopo il successo', () async {
    final deleted = <String>[];

    final result = await PhotoUpdateSaver(
      upload: ({required fileName, required localFile}) async => true,
      deleteRemote: (fileName) async => deleted.add(fileName),
    ).save(
      prefix: 'doc',
      newImageFile: newPhoto,
      keepImageName: 'doc_old.jpg',
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async {
        expect(imageName, startsWith('doc_'));
        expect(imageName, isNot('doc_old.jpg'));
        return true;
      },
      now: DateTime.fromMillisecondsSinceEpoch(5000),
    );

    expect(result.status, PhotoSaveStatus.success);
    expect(result.imageName, 'doc_5000.jpg');
    expect(deleted, ['doc_old.jpg']);
    expect(await oldPhoto.exists(), isFalse);
    final saved = File(p.join(tempDir.path, 'doc_5000.jpg'));
    expect(await saved.exists(), isTrue);
  });

  test('se l\'upload fallisce non tocca il documento né la vecchia foto', () async {
    final deleted = <String>[];
    var persistCalled = false;

    final result = await saver(uploadOk: false, deleted: deleted).save(
      prefix: 'doc',
      newImageFile: newPhoto,
      keepImageName: 'doc_old.jpg',
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async {
        persistCalled = true;
        return true;
      },
      now: DateTime.fromMillisecondsSinceEpoch(6000),
    );

    expect(result.status, PhotoSaveStatus.uploadFailed);
    expect(persistCalled, isFalse);
    expect(deleted, isEmpty);
    expect(await oldPhoto.exists(), isTrue);
    expect(await File(p.join(tempDir.path, 'doc_6000.jpg')).exists(), isFalse);
  });

  test('se il salvataggio fallisce rimuove solo la nuova foto orfana', () async {
    final deleted = <String>[];

    final result = await saver(deleted: deleted).save(
      prefix: 'doc',
      newImageFile: newPhoto,
      keepImageName: 'doc_old.jpg',
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async => false,
      now: DateTime.fromMillisecondsSinceEpoch(7000),
    );

    expect(result.status, PhotoSaveStatus.saveFailed);
    expect(deleted, ['doc_7000.jpg']);
    expect(await oldPhoto.exists(), isTrue);
    expect(await File(p.join(tempDir.path, 'doc_7000.jpg')).exists(), isFalse);
  });

  test('se il salvataggio lancia un\'eccezione rimuove solo la nuova foto orfana', () async {
    final deleted = <String>[];

    final result = await saver(deleted: deleted).save(
      prefix: 'doc',
      newImageFile: newPhoto,
      keepImageName: 'doc_old.jpg',
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async => throw Exception('firestore non disponibile'),
      now: DateTime.fromMillisecondsSinceEpoch(8000),
    );

    expect(result.status, PhotoSaveStatus.saveFailed);
    expect(deleted, ['doc_8000.jpg']);
    expect(await oldPhoto.exists(), isTrue);
  });

  test('rimozione foto: cancella la vecchia solo dopo il salvataggio riuscito', () async {
    final deleted = <String>[];

    final result = await saver(deleted: deleted).save(
      prefix: 'doc',
      newImageFile: null,
      keepImageName: null,
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async {
        expect(imageName, isNull);
        return true;
      },
    );

    expect(result.status, PhotoSaveStatus.success);
    expect(result.imageName, isNull);
    expect(deleted, ['doc_old.jpg']);
    expect(await oldPhoto.exists(), isFalse);
  });

  test('rimozione foto fallita: la vecchia foto resta intatta', () async {
    final deleted = <String>[];

    final result = await saver(deleted: deleted).save(
      prefix: 'doc',
      newImageFile: null,
      keepImageName: null,
      existingImageName: 'doc_old.jpg',
      appDirPath: tempDir.path,
      persist: (imageName) async => false,
    );

    expect(result.status, PhotoSaveStatus.saveFailed);
    expect(deleted, isEmpty);
    expect(await oldPhoto.exists(), isTrue);
  });
}
