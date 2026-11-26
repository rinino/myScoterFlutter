import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:path/path.dart' as p;

import 'image_decode_size.dart';
import 'image_sync_policy.dart';

class LocalImageCache {
  static final LocalImageCache shared = LocalImageCache._internal();
  LocalImageCache._internal();

  // Evita di ripetere la stessa ricerca (stat su disco + eventuale download)
  // a ogni rebuild dei widget che mostrano l'immagine
  final Map<String, Future<File?>> _cache = {};

  Future<File?> getImage(String? imagePath) {
    if (imagePath == null || imagePath.isEmpty) return Future.value(null);
    if (imagePath.startsWith('http')) return Future.value(null);

    final fileName = imagePath.split('/').last;
    final cached = _cache[fileName];
    if (cached != null) return cached;

    final future = _loadImage(fileName);
    _cache[fileName] = future;

    // Se il caricamento non produce un file (offline, immagine non ancora
    // presente su Storage, ...) togliamo il future fallito dalla cache:
    // così il prossimo rebuild può riprovare invece di restare bloccato su null.
    future.then((file) {
      if (file == null) _cache.remove(fileName);
    }, onError: (_) {
      _cache.remove(fileName);
    });

    return future;
  }

  Future<File?> _loadImage(String fileName) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final localFile = File(p.join(docsDir.path, fileName));

    // 1. OTTIMIZZAZIONE CACHE: Se il file esiste già, caricalo istantaneamente!
    if (await localFile.exists()) {
      return localFile;
    }

    // 2. SE NON ESISTE (Telefono nuovo o foto aggiornata da un altro dispositivo) -> Scarica dal Cloud!
    final userId = FirebaseAuth.instance.currentUser?.uid;
    if (userId == null) return null;

    // Un errore di rete temporaneo non deve lasciare il segnaposto per sempre:
    // riproviamo con backoff. Gli errori deterministici (file assente o
    // permessi) non vengono ritentati.
    for (var attempt = 1; attempt <= imageDownloadMaxAttempts; attempt++) {
      try {
        final storageRef = FirebaseStorage.instance.ref().child("images/$userId/$fileName");
        final data = await storageRef.getData(10 * 1024 * 1024); // max 10MB

        if (data != null) {
          await localFile.writeAsBytes(data, flush: true);
          debugPrint("ADR: ✅ Immagine scaricata e cachata da Firebase: $fileName");
          return localFile;
        }
      } on FirebaseException catch (e) {
        // object-not-found = il file non esiste in Storage (dato orfano);
        // network-request-failed/unknown = problema di rete o DNS.
        debugPrint("ADR: ❌ Storage $fileName [${e.code}] tentativo $attempt/$imageDownloadMaxAttempts: ${e.message}");
        if (!shouldRetryImageDownload(e.code)) return null;
      } catch (e) {
        debugPrint("ADR: ❌ Errore caricamento immagine $fileName tentativo $attempt/$imageDownloadMaxAttempts: $e");
      }

      if (attempt < imageDownloadMaxAttempts) {
        await Future.delayed(imageDownloadRetryDelay(attempt));
      }
    }

    return null;
  }

  // Chiamato solo al Logout o Cambio Account
  Future<void> clearCache() async {
    _cache.clear();
    final docsDir = await getApplicationDocumentsDirectory();
    final files = docsDir.listSync();
    for (var file in files) {
      if (file is File && (file.path.toLowerCase().endsWith('.jpg') || file.path.toLowerCase().endsWith('.png'))) {
        await file.delete();
      }
    }
    debugPrint("ADR: 🧹 Cache locale svuotata.");
  }

  /// Svuota solo la memoria (i file restano su disco).
  /// Serve dopo un ripristino: i file sono appena stati riscritti, ma i widget
  /// potrebbero avere ancora in cache i future della versione precedente.
  void clearMemoryCache() => _cache.clear();
}

class CloudSyncImage extends StatelessWidget {
  final String? imagePath;
  final BoxFit fit;
  final double? width;
  final double? height;

  const CloudSyncImage({super.key, required this.imagePath, this.fit = BoxFit.cover, this.width, this.height});

  /// Decodifica l'immagine alla dimensione reale di visualizzazione invece che
  /// a piena risoluzione: meno memoria e meno lavoro sulla GPU.
  /// Alcuni widget usano `double.infinity` per occupare la larghezza
  /// disponibile: in quel caso non esiste una dimensione di cache calcolabile.
  int? _decodeSize(BuildContext context, double? logicalSize) =>
      decodeImageCacheSize(logicalSize, MediaQuery.devicePixelRatioOf(context));

  @override
  Widget build(BuildContext context) {
    if (imagePath == null || imagePath!.isEmpty) return _placeholder();

    // Decodifichiamo usando il lato più significativo disponibile
    final int? cacheWidth = _decodeSize(context, width);
    final int? cacheHeight = cacheWidth == null ? _decodeSize(context, height) : null;

    if (imagePath!.startsWith('http')) {
      return Image.network(
        imagePath!,
        fit: fit,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        errorBuilder: (c, e, s) => _placeholder(),
      );
    }

    return FutureBuilder<File?>(
      future: LocalImageCache.shared.getImage(imagePath),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return SizedBox(width: width, height: height, child: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
        }
        if (snapshot.hasData && snapshot.data != null) {
          // Usiamo ValueKey per forzare il refresh visivo se il path cambia
          return Image.file(
            snapshot.data!,
            fit: fit,
            width: width,
            height: height,
            cacheWidth: cacheWidth,
            cacheHeight: cacheHeight,
            key: ValueKey(snapshot.data!.path),
          );
        }
        return _placeholder();
      },
    );
  }

  Widget _placeholder() => Container(color: Colors.grey[200], width: width, height: height, child: const Icon(Icons.broken_image, color: Colors.grey));
}