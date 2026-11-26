import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'; // FIX PRO: Haptic Feedback
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:myscooter/core/auth/auth_manager.dart';
import 'package:myscooter/core/providers/message_provider.dart';
import 'package:myscooter/core/services/local_image_cache.dart';
import 'package:myscooter/l10n/app_localizations.dart';
import '../models/utente_profilo.dart';
import '../utils/profile_constants.dart';
import '../utils/profile_photo_saver.dart';

import 'package:myscooter/core/theme/app_colors.dart';
import 'package:myscooter/core/widgets/glass_background.dart';
import 'package:myscooter/core/widgets/custom_glass_card.dart'; // FIX PRO

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _nomeController = TextEditingController();
  final _cognomeController = TextEditingController();
  bool _isLoading = true;
  bool _isSaving = false;
  File? _newProfileImage;
  UtenteProfilo? _utenteProfilo;
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _nomeController.dispose();
    _cognomeController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    if (_currentUser == null) return;
    try {
      // Il profilo condiviso vive in `users` (struttura Swift); il vecchio
      // documento `utenti`, se presente, viene copiato una volta sola.
      await AuthManager.shared.ensureCloudProfile();

      final db = FirebaseFirestore.instance;
      var doc = await db.collection('users').doc(_currentUser.uid).get();
      if (!doc.exists) {
        doc = await db.collection('utenti').doc(_currentUser.uid).get();
      }

      if (doc.exists) {
        _utenteProfilo = UtenteProfilo.fromMap(doc.data()!, doc.id);
        _nomeController.text = _utenteProfilo!.nome;
        _cognomeController.text = _utenteProfilo!.cognome;
      } else {
        if (_currentUser.displayName != null) {
          final parti = _currentUser.displayName!.split(' ');
          _nomeController.text = parti.first;
          if (parti.length > 1) {
            _cognomeController.text = parti.sublist(1).join(' ');
          }
        }
      }
    } catch (e) {
      debugPrint("Errore caricamento profilo: $e");
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickImage() async {
    HapticFeedback.lightImpact(); // FIX PRO
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(
        source: ImageSource.gallery,
        maxHeight: 400,
        maxWidth: 400,
        imageQuality: 60
    );
    if (pickedFile != null) {
      setState(() => _newProfileImage = File(pickedFile.path));
    }
  }

  Future<void> _saveProfile() async {
    if (_currentUser == null) return;
    HapticFeedback.mediumImpact(); // FIX PRO
    setState(() => _isSaving = true);
    final l10n = AppLocalizations.of(context)!;

    try {
      final uid = _currentUser.uid;
      final appDir = await getApplicationDocumentsDirectory();
      final storageRef = FirebaseStorage.instance.ref().child("images/$uid/$profilePhotoFileName");

      // Prima l'upload, poi la copia locale: il nome file è fisso, quindi non
      // va sovrascritto se l'upload non è andato a buon fine.
      final photoResult = await ProfilePhotoSaver(
        uploadAvatar: (pickedFile) async {
          try {
            await storageRef.putFile(pickedFile);
            return true;
          } catch (e) {
            debugPrint("Errore upload foto profilo: $e");
            return false;
          }
        },
        migrateLegacy: (stored) => AuthManager.shared.migrateLegacyProfilePhoto(uid, stored),
        writeLocal: (fileName, bytes) async {
          final localFile = File(p.join(appDir.path, fileName));
          await localFile.writeAsBytes(bytes, flush: true);
          await FileImage(localFile).evict();
          LocalImageCache.shared.clearMemoryCache();
        },
      ).resolve(
        newImageFile: _newProfileImage,
        storedPhoto: _utenteProfilo?.nomeFotoProfilo,
      );

      if (!photoResult.ok) {
        if (mounted) {
          ref.read(messageProvider.notifier).show(l10n.imageUploadFailed, type: MessageType.error);
        }
        return;
      }

      final photoValue = photoResult.photoValue;

      // L'avatar Auth resta un URL: serve solo come fallback quando il profilo
      // non ha una foto propria. Un errore qui non deve bloccare il salvataggio.
      try {
        if (photoValue == profilePhotoFileName) {
          final url = await storageRef.getDownloadURL();
          await _currentUser.updatePhotoURL(url);
        } else if (photoValue != null && photoValue.startsWith('http')) {
          await _currentUser.updatePhotoURL(photoValue);
        }
      } catch (e) {
        debugPrint("Errore aggiornamento photoURL Auth: $e");
      }

      final fullName = "${_nomeController.text.trim()} ${_cognomeController.text.trim()}".trim();
      if (fullName.isNotEmpty) {
        await _currentUser.updateDisplayName(fullName);
      }

      final newProfile = UtenteProfilo(
        id: uid,
        email: _currentUser.email ?? "no-email",
        nome: _nomeController.text.trim(),
        cognome: _cognomeController.text.trim(),
        nomeFotoProfilo: photoValue,
        provider: _utenteProfilo?.provider ?? "email",
        dataRegistrazione: _utenteProfilo?.dataRegistrazione,
      );

      // Stessa collezione e stesso schema della app Swift; `merge` preserva
      // eventuali campi scritti da iOS.
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set(newProfile.toMap(), SetOptions(merge: true));

      if (mounted) {
        ref.read(messageProvider.notifier).show(l10n.profiloAggiornato, type: MessageType.success);
        context.pop();
      }
    } catch (e) {
      debugPrint("Errore salvataggio profilo: $e");
      if (mounted) {
        ref.read(messageProvider.notifier).show(l10n.erroreSalvataggio, type: MessageType.error);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final photoToDisplay = _utenteProfilo?.nomeFotoProfilo ?? _currentUser?.photoURL;

    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(l10n.modificaProfilo),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (!_isLoading)
            IconButton(
                icon: const Icon(Icons.check, color: AppColors.primaryBlue),
                onPressed: _isSaving ? null : _saveProfile
            )
        ],
      ),
      body: Stack(
        children: [
          const GlassBackground(
            primaryColor: AppColors.primaryBlue,
            secondaryColor: AppColors.secondaryCyan,
          ),
          SafeArea(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
              padding: const EdgeInsets.all(24.0),
              children: [
                Center(
                  child: GestureDetector(
                    onTap: _pickImage,
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        ClipOval(
                          child: Container(
                            width: 120,
                            height: 120,
                            color: Colors.grey.shade300,
                            child: _newProfileImage != null
                                ? Image.file(
                                    _newProfileImage!,
                                    fit: BoxFit.cover,
                                    cacheWidth: (120 * MediaQuery.devicePixelRatioOf(context)).round(),
                                    cacheHeight: (120 * MediaQuery.devicePixelRatioOf(context)).round(),
                                  )
                                : (photoToDisplay != null && photoToDisplay.isNotEmpty)
                                ? CloudSyncImage(imagePath: photoToDisplay, width: 120, height: 120, fit: BoxFit.cover)
                                : const Icon(Icons.person, size: 60, color: Colors.white),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                              color: AppColors.primaryBlue,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2)
                          ),
                          child: const Icon(Icons.camera_alt, color: Colors.white, size: 20),
                        )
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                CustomGlassCard(
                  borderColors: [
                    Colors.blue.withOpacity(0.4),
                    Colors.cyan.withOpacity(0.15),
                    Colors.transparent,
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        _buildModernTextField(null, l10n.emailLabel, Icons.lock, initialValue: _currentUser?.email ?? "N/A", isEnabled: false),
                        const Divider(height: 1),
                        _buildModernTextField(_nomeController, l10n.nomeLabel, Icons.person_outline),
                        const Divider(height: 1),
                        _buildModernTextField(_cognomeController, l10n.cognomeLabel, Icons.person_outline),
                      ],
                    ),
                  ),
                ),

                if (_isSaving)
                  const Padding(
                      padding: EdgeInsets.only(top: 24),
                      child: Center(child: CircularProgressIndicator())
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModernTextField(
      TextEditingController? controller, String label, IconData icon, {
        String? initialValue, bool isEnabled = true,
      }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, color: AppColors.primaryBlue.withOpacity(0.8), size: 22),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              controller: controller,
              initialValue: initialValue,
              enabled: isEnabled,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: label,
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}