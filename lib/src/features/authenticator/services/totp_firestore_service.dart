import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_crypto_service.dart';

class CloudTotpVaultSnapshot {
  final WrappedVaultKey? wrappedDek;
  final List<EncryptedTotpEntry> entries;
  final Set<String> deletedIds;

  const CloudTotpVaultSnapshot({
    this.wrappedDek,
    this.entries = const [],
    this.deletedIds = const {},
  });
}

/// Independent Firestore persistence for encrypted TOTP authenticator entries.
///
/// Uses its own dedicated top-level collection `rexon_home_totp_vault` keyed by
/// Firebase `uid` and never touches `blogs`, `templates`, chat history, or SFTP.
class TotpFirestoreService {
  TotpFirestoreService._();

  static const String collectionName = 'rexon_home_totp_vault';

  static bool get isAvailable {
    try {
      return Firebase.apps.isNotEmpty &&
          FirebaseAuth.instance.currentUser?.uid.isNotEmpty == true;
    } catch (_) {
      return false;
    }
  }

  static String? get currentUid {
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static DocumentReference<Map<String, dynamic>>? _vaultDoc() {
    final uid = currentUid;
    if (uid == null || uid.isEmpty) return null;
    return FirebaseFirestore.instance.collection(collectionName).doc(uid);
  }

  static Future<CloudTotpVaultSnapshot?> fetchVault() async {
    final doc = _vaultDoc();
    if (doc == null) return null;

    final snap = await doc.get();
    if (!snap.exists) {
      return const CloudTotpVaultSnapshot();
    }
    final data = snap.data();
    if (data == null) {
      return const CloudTotpVaultSnapshot();
    }

    WrappedVaultKey? wrappedDek;
    final rawWrapped = data['wrappedDek'];
    if (rawWrapped is Map<String, dynamic>) {
      wrappedDek = WrappedVaultKey.fromJson(rawWrapped);
    } else if (rawWrapped is Map) {
      wrappedDek =
          WrappedVaultKey.fromJson(Map<String, dynamic>.from(rawWrapped));
    }

    final entries = <EncryptedTotpEntry>[];
    final rawEntries = data['entries'];
    if (rawEntries is List) {
      for (final item in rawEntries) {
        if (item is Map) {
          final parsed =
              EncryptedTotpEntry.fromJson(Map<String, dynamic>.from(item));
          if (parsed.id.isNotEmpty && parsed.ct.isNotEmpty) {
            entries.add(parsed);
          }
        }
      }
    }

    final deletedIds = <String>{};
    final rawDeleted = data['deletedIds'];
    if (rawDeleted is List) {
      for (final id in rawDeleted) {
        if (id is String && id.trim().isNotEmpty) {
          deletedIds.add(id.trim());
        }
      }
    }

    return CloudTotpVaultSnapshot(
      wrappedDek: wrappedDek,
      entries: entries,
      deletedIds: deletedIds,
    );
  }

  static Future<void> saveVault({
    required List<EncryptedTotpEntry> entries,
    required Set<String> deletedIds,
    WrappedVaultKey? wrappedDek,
  }) async {
    final doc = _vaultDoc();
    final uid = currentUid;
    if (doc == null || uid == null || uid.isEmpty) return;

    final payload = <String, dynamic>{
      'ownerUid': uid,
      'type': 'totp_vault',
      'version': 1,
      'entryCount': entries.length,
      'entries': entries.map((e) => e.toJson()).toList(),
      'deletedIds': deletedIds.take(200).toList(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (wrappedDek != null) {
      payload['wrappedDek'] = wrappedDek.toJson();
    }
    await doc.set(payload, SetOptions(merge: true));
  }
}

