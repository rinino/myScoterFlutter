import 'dart:math';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart'; // FIX: Necessario per pulizia e creazione profilo
import 'package:firebase_storage/firebase_storage.dart'; // FIX: Necessario per pulizia storage
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:google_sign_in/google_sign_in.dart' as g_sign_in;

import '../database/migration_manager.dart';
import '../services/image_sync_policy.dart';
import '../services/local_image_cache.dart';
import '../../features/profilo/utils/profile_constants.dart';
import '../../features/profilo/utils/profile_sync.dart';

class AuthManager extends ChangeNotifier {
  static final AuthManager shared = AuthManager._internal();
  AuthManager._internal();

  String? currentUserId;
  bool isSyncing = false;
  String currentNonce = "";
  Future<void>? _ensureCloudProfileInFlight;
  Future<bool>? _signInAnonymouslyInFlight;

  void setSyncing(bool value) {
    isSyncing = value;
    notifyListeners();
  }

  // --- OSPITE ---

  /// Garantisce che ci sia una sessione Firebase prima di scrivere dati
  /// (Firestore/Storage hanno bisogno di un uid).
  ///
  /// - Se esiste già un utente lo riusa (account vero o ospite);
  /// - altrimenti crea la sessione anonima, come fa la versione Swift;
  /// - è single-flight: chiamate concorrenti attendono la stessa richiesta;
  /// - ritorna `false` se l'accesso fallisce, così il chiamante può mostrare
  ///   un errore invece di un falso successo. In caso di fallimento la
  ///   richiesta successiva riprova.
  Future<bool> ensureSignedIn() {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser != null) {
      _onUserAvailable(currentUser.uid);
      return Future.value(true);
    }
    return _signInAnonymouslyInFlight ??= _signInAnonymously().whenComplete(() {
      _signInAnonymouslyInFlight = null;
    });
  }

  Future<void> signInAnonymously() async {
    await ensureSignedIn();
  }

  Future<bool> _signInAnonymously() async {
    try {
      final userCredential = await FirebaseAuth.instance.signInAnonymously();
      final user = userCredential.user;
      if (user == null) return false;
      _onUserAvailable(user.uid);
      return true;
    } catch (e) {
      debugPrint("ADR: Errore signInAnonymously - $e");
      return false;
    }
  }

  void _onUserAvailable(String uid) {
    if (currentUserId == uid) return;
    currentUserId = uid;
    notifyListeners();
    MigrationManager.shared.eseguiMigrazioneSeNecessario(userId: uid);
  }

  // --- EMAIL E PASSWORD ---
  Future<String?> registerWithEmail(String email, String password) async {
    try {
      setSyncing(true);
      final currentUser = FirebaseAuth.instance.currentUser;
      User? finalUser;

      if (currentUser != null && currentUser.isAnonymous) {
        try {
          final credential = EmailAuthProvider.credential(email: email, password: password);
          final result = await currentUser.linkWithCredential(credential);
          finalUser = result.user;
          await finalUser?.sendEmailVerification();
        } on FirebaseAuthException catch (e) {
          if (e.code == 'credential-already-in-use') {
            return "Email già in uso. Vai su 'Accedi' per fare il login.";
          }
          return e.message;
        }
      } else {
        final creds = await FirebaseAuth.instance.createUserWithEmailAndPassword(email: email, password: password);
        finalUser = creds.user;
        await finalUser?.sendEmailVerification();
      }

      // FIX: Crea il documento del profilo utente per coerenza con iOS
      if (finalUser != null) {
        await ensureCloudProfile();
      }

      currentUserId = FirebaseAuth.instance.currentUser?.uid;
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      return e.message;
    } finally {
      setSyncing(false);
    }
  }

  Future<String?> signInWithEmail(String email, String password) async {
    try {
      setSyncing(true);

      final currentUser = FirebaseAuth.instance.currentUser;
      final previousUid = currentUser?.uid;

      // FIX: Rileviamo l'UID dell'Ospite prima di fare il login
      final oldAnonymousUid = currentUser?.isAnonymous == true ? previousUid : null;

      final creds = await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);

      // FIX: Se l'utente era un ospite e ha fatto login su un account esistente, distruggiamo i dati fantasma
      if (oldAnonymousUid != null && oldAnonymousUid != creds.user?.uid) {
        await _deleteGhostData(oldAnonymousUid);
      }

      // Solo dopo un login riuscito e solo se l'account è cambiato.
      await _clearLocalImagesIfUserChanged(previousUid, creds.user?.uid);

      currentUserId = creds.user?.uid;
      notifyListeners();
      return null;
    } on FirebaseAuthException catch (e) {
      return e.message;
    } finally {
      setSyncing(false);
    }
  }

  Future<void> sendEmailVerification() async {
    await FirebaseAuth.instance.currentUser?.sendEmailVerification();
  }

  bool isEmailVerified() {
    return FirebaseAuth.instance.currentUser?.emailVerified ?? false;
  }

  // --- GOOGLE ---
  Future<bool> signInWithGoogle() async {
    try {
      setSyncing(true);
      final g_sign_in.GoogleSignIn googleSignIn = g_sign_in.GoogleSignIn(scopes: ['email', 'profile']);

      final g_sign_in.GoogleSignInAccount? googleUser = await googleSignIn.signIn();
      if (googleUser == null) return false;

      final g_sign_in.GoogleSignInAuthentication googleAuth = await googleUser.authentication;

      final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken
      );

      final currentUser = FirebaseAuth.instance.currentUser;
      final previousUid = currentUser?.uid;
      User? finalUser;

      if (currentUser != null && currentUser.isAnonymous) {
        final oldAnonymousUid = currentUser.uid;
        try {
          final res = await currentUser.linkWithCredential(credential);
          finalUser = res.user;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'credential-already-in-use') {
            final res = await FirebaseAuth.instance.signInWithCredential(credential);
            finalUser = res.user;
            // FIX: Distruzione dati fantasma
            await _deleteGhostData(oldAnonymousUid);
          } else {
            rethrow;
          }
        }
      } else {
        final res = await FirebaseAuth.instance.signInWithCredential(credential);
        finalUser = res.user;
      }

      await _clearLocalImagesIfUserChanged(previousUid, finalUser?.uid);

      if (finalUser != null) {
        await ensureCloudProfile();
      }

      currentUserId = FirebaseAuth.instance.currentUser?.uid;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint("ADR: Errore Google SignIn - $e");
      return false;
    } finally {
      setSyncing(false);
    }
  }

  // --- APPLE ---
  Future<bool> signInWithApple() async {
    try {
      setSyncing(true);
      final nonce = generateRandomNonce();
      final appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
        nonce: sha256ofString(nonce),
      );

      final oauthCredential = OAuthProvider('apple.com').credential(idToken: appleCredential.identityToken, rawNonce: nonce);
      final currentUser = FirebaseAuth.instance.currentUser;
      final previousUid = currentUser?.uid;
      User? finalUser;

      if (currentUser != null && currentUser.isAnonymous) {
        final oldAnonymousUid = currentUser.uid;
        try {
          final res = await currentUser.linkWithCredential(oauthCredential);
          finalUser = res.user;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'credential-already-in-use') {
            final res = await FirebaseAuth.instance.signInWithCredential(oauthCredential);
            finalUser = res.user;
            // FIX: Distruzione dati fantasma
            await _deleteGhostData(oldAnonymousUid);
          } else {
            rethrow;
          }
        }
      } else {
        final res = await FirebaseAuth.instance.signInWithCredential(oauthCredential);
        finalUser = res.user;
      }

      await _clearLocalImagesIfUserChanged(previousUid, finalUser?.uid);

      if (finalUser != null) {
        await ensureCloudProfile();
      }

      currentUserId = FirebaseAuth.instance.currentUser?.uid;
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint("ADR: Errore Apple SignIn - $e");
      return false;
    } finally {
      setSyncing(false);
    }
  }

  // --- LOGOUT ---
  Future<void> signOut() async {
    setSyncing(true);
    try {
      await FirebaseAuth.instance.signOut();

      final g_sign_in.GoogleSignIn googleSignIn = g_sign_in.GoogleSignIn();
      await googleSignIn.signOut();

      currentUserId = null;
      await LocalImageCache.shared.clearCache();

      notifyListeners();
      await signInAnonymously();
    } catch (e) {
      debugPrint("ADR: Errore SignOut - $e");
    } finally {
      setSyncing(false);
    }
  }

  // --- METODI PRIVATI DI SUPPORTO (PULIZIA E COERENZA DB) ---

  /// Svuota la cache immagini locale solo se l'utente è cambiato davvero.
  /// Un login fallito (o un nuovo login sullo stesso account) non deve
  /// cancellare le foto già scaricate, che altrimenti andrebbero riscaricate
  /// tutte e resterebbero invisibili se la rete non è disponibile.
  Future<void> _clearLocalImagesIfUserChanged(String? previousUid, String? newUid) async {
    if (!shouldClearLocalImagesOnUserChange(previousUid, newUid)) return;
    await LocalImageCache.shared.clearCache();
  }

  Future<void> _deleteGhostData(String uid) async {
    try {
      final db = FirebaseFirestore.instance;
      final storage = FirebaseStorage.instance;
      final collections = ['scooters', 'rifornimenti', 'manutenzioni', 'documenti'];

      WriteBatch batch = db.batch();

      for (String collection in collections) {
        final snap = await db.collection(collection).where('userId', isEqualTo: uid).get();
        for (var doc in snap.docs) {
          batch.delete(doc.reference);
        }
      }

      // I profili usano l'UID come ID documento, non hanno un campo userId.
      batch.delete(db.collection('users').doc(uid));
      batch.delete(db.collection('utenti').doc(uid));

      await batch.commit();

      // Elimina Immagini Orfane su Storage
      try {
        final listResult = await storage.ref("images/$uid").listAll();
        for (var item in listResult.items) {
          await item.delete();
        }
      } catch (_) {}

    } catch (e) {
      debugPrint("ADR: Errore eliminazione dati fantasma: $e");
    }
  }

  /// Allinea il profilo cloud alla struttura usata da Swift (`users/<uid>`).
  ///
  /// È idempotente: se `users/<uid>` esiste non viene toccato, così i dati
  /// scritti dall'iPhone non vengono mai sovrascritti. Se manca, viene creato
  /// copiando il vecchio profilo `utenti` o i dati Auth, migrando la foto al
  /// nome file `profile_avatar.jpg`.
  Future<void> ensureCloudProfile() {
    return _ensureCloudProfileInFlight ??= _ensureCloudProfile().whenComplete(() {
      _ensureCloudProfileInFlight = null;
    });
  }

  Future<void> _ensureCloudProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return;

    try {
      final sync = ProfileSync(
        read: (collection, uid) async {
          final doc = await FirebaseFirestore.instance.collection(collection).doc(uid).get();
          return doc.exists ? doc.data() : null;
        },
        write: (collection, uid, data) async {
          await FirebaseFirestore.instance
              .collection(collection)
              .doc(uid)
              .set(data, SetOptions(merge: true));
        },
      );

      await sync.ensureUsersProfile(
        uid: user.uid,
        fallback: {
          'email': user.email ?? '',
          'nome': _firstName(user.displayName),
          'cognome': _restOfName(user.displayName),
          'nomeFotoProfilo': null,
          'provider': _providerFrom(user),
          'dataRegistrazione': Timestamp.fromDate(DateTime.now()),
        },
        migratePhoto: (stored) => migrateLegacyProfilePhoto(user.uid, stored),
      );
    } catch (e) {
      debugPrint("ADR: Errore allineamento profilo su users: $e");
    }
  }

  /// Copia la vecchia foto profilo (`profile.jpg` o URL) in
  /// `profile_avatar.jpg`, così anche l'app Swift la può mostrare.
  Future<String?> migrateLegacyProfilePhoto(String uid, String stored) async {
    try {
      final storage = FirebaseStorage.instance;
      final sourceRef = stored.startsWith('http')
          ? storage.refFromURL(stored)
          : storage.ref().child('images/$uid/${p.basename(stored)}');
      final data = await sourceRef.getData(10 * 1024 * 1024);
      if (data == null) return null;

      await storage.ref().child('images/$uid/$profilePhotoFileName').putData(data);

      final docsDir = await getApplicationDocumentsDirectory();
      final localFile = File(p.join(docsDir.path, profilePhotoFileName));
      await localFile.writeAsBytes(data, flush: true);
      await FileImage(localFile).evict();
      LocalImageCache.shared.clearMemoryCache();

      return profilePhotoFileName;
    } catch (e) {
      debugPrint("ADR: Migrazione foto profilo non riuscita: $e");
      return null;
    }
  }

  String _firstName(String? displayName) {
    final name = displayName?.trim() ?? '';
    return name.isEmpty ? '' : name.split(RegExp(r'\s+')).first;
  }

  String _restOfName(String? displayName) {
    final parts = (displayName ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    return parts.length > 1 ? parts.sublist(1).join(' ') : '';
  }

  String _providerFrom(User user) {
    final providerId = user.providerData.isNotEmpty ? user.providerData.first.providerId : '';
    if (providerId == 'google.com') return 'google';
    if (providerId == 'apple.com') return 'apple';
    return 'email';
  }

  String generateRandomNonce([int length = 32]) {
    const charset = '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(length, (_) => charset[random.nextInt(charset.length)]).join();
  }

  String sha256ofString(String input) {
    return sha256.convert(utf8.encode(input)).toString();
  }
}