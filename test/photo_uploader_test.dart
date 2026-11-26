import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:myscooter/core/services/photo_uploader.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late File source;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('photo_uploader_test_');
    source = File(p.join(tempDir.path, 'source.jpg'));
    await source.writeAsBytes([1, 2, 3, 4, 5]);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('usa il prefisso richiesto e restituisce il nome salvato', () async {
    final uploads = <String, File>{};
    final uploader = PhotoUploader(
      prefix: 'doc',
      upload: ({required fileName, required localFile}) async {
        uploads[fileName] = localFile;
        return true;
      },
    );

    final name = await uploader.upload(
      newImageFile: source,
      appDirPath: tempDir.path,
      now: DateTime.fromMillisecondsSinceEpoch(1795639863391),
    );

    expect(name, 'doc_1795639863391.jpg');
    final saved = File(p.join(tempDir.path, name!));
    expect(await saved.exists(), isTrue);
    expect(await saved.readAsBytes(), [1, 2, 3, 4, 5]);
    expect(uploads.keys, [name]);
    expect(uploads[name]!.path, saved.path);
  });

  test('mantiene l\'estensione originale del file', () async {
    final png = File(p.join(tempDir.path, 'source.png'));
    await png.writeAsBytes([9, 9, 9]);
    final uploader = PhotoUploader(
      prefix: 'maint',
      upload: ({required fileName, required localFile}) async => true,
    );

    final name = await uploader.upload(
      newImageFile: png,
      appDirPath: tempDir.path,
      now: DateTime.fromMillisecondsSinceEpoch(1000),
    );

    expect(name, 'maint_1000.png');
  });

  test('se l\'upload fallisce restituisce null e non lascia copie orfane', () async {
    final uploader = PhotoUploader(
      prefix: 'doc',
      upload: ({required fileName, required localFile}) async => false,
    );

    final name = await uploader.upload(
      newImageFile: source,
      appDirPath: tempDir.path,
      now: DateTime.fromMillisecondsSinceEpoch(2000),
    );

    expect(name, isNull);
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('doc_'));
    expect(leftovers, isEmpty);
  });

  test('se l\'upload lancia un\'eccezione restituisce null e pulisce la copia', () async {
    final uploader = PhotoUploader(
      prefix: 'maint',
      upload: ({required fileName, required localFile}) async {
        throw const SocketException('rete assente');
      },
    );

    final name = await uploader.upload(
      newImageFile: source,
      appDirPath: tempDir.path,
      now: DateTime.fromMillisecondsSinceEpoch(3000),
    );

    expect(name, isNull);
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('maint_'));
    expect(leftovers, isEmpty);
  });
}
