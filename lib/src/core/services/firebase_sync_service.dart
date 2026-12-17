import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';

class FirebaseSyncStatus {
  final bool initialized;
  final bool authenticated;
  final String? uid;
  final String? lastError;
  final DateTime? lastSyncAt;

  const FirebaseSyncStatus({
    required this.initialized,
    required this.authenticated,
    this.uid,
    this.lastError,
    this.lastSyncAt,
  });
}

class FirebaseSyncService {
  FirebaseSyncService._();

  // Dedicated top-level collections completely isolated from `blogs` & `templates`.
  static const String _chatHistoryCollection = 'rexon_home_chat_history';
  static const String _sftpCredentialsCollection =
      'rexon_home_sftp_credentials';
  static const String _totpVaultCollection = 'rexon_home_totp_vault';
  static const int _maxChatDocBytes = 750 * 1024;

  static String? _lastError;
  static DateTime? _lastSyncAt;

  static bool get isInitialized {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static String? get currentUid {
    if (!isInitialized) return null;
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static String? get currentPhotoUrl {
    if (!isInitialized) return null;
    try {
      return FirebaseAuth.instance.currentUser?.photoURL;
    } catch (_) {
      return null;
    }
  }

  static FirebaseSyncStatus get status => FirebaseSyncStatus(
        initialized: isInitialized,
        authenticated: currentUid != null,
        uid: currentUid,
        lastError: _lastError,
        lastSyncAt: _lastSyncAt,
      );

  static Future<String?> signInWithGoogleTokens({
    String? idToken,
    String? accessToken,
  }) async {
    if (!isInitialized) return null;
    final existing = currentUid;
    if (existing != null) return existing;
    if ((idToken == null || idToken.isEmpty) &&
        (accessToken == null || accessToken.isEmpty)) {
      return null;
    }

    try {
      final cred = GoogleAuthProvider.credential(
        idToken: idToken,
        accessToken: accessToken,
      );
      final userCred = await FirebaseAuth.instance.signInWithCredential(cred);
      _lastError = null;
      return userCred.user?.uid;
    } catch (e) {
      _lastError = e.toString();
      return null;
    }
  }

  /// Pure check whether any Firestore user document already contains persisted data.
  static bool hasUserDataSnapshot({
    Map<String, dynamic>? chatData,
    Map<String, dynamic>? sftpData,
    Map<String, dynamic>? totpData,
  }) {
    final hasChat =
        chatData != null && ((chatData['sessions'] as List?)?.isNotEmpty == true);
    final hasSftp =
        sftpData != null && ((sftpData['profiles'] as List?)?.isNotEmpty == true);
    final hasTotp = totpData != null &&
        (((totpData['entries'] as List?)?.isNotEmpty == true) ||
            totpData['wrappedDek'] is Map);
    return hasChat || hasSftp || hasTotp;
  }

  /// Returns `true` if the signed-in user already has Hermes history, SFTP
  /// profiles, or encrypted TOTP keys stored in Firestore.
  static Future<bool> hasExistingUserData() async {
    final uid = currentUid;
    if (!isInitialized || uid == null || uid.isEmpty) return false;
    try {
      final db = FirebaseFirestore.instance;
      final snaps = await Future.wait([
        db.collection(_chatHistoryCollection).doc(uid).get(),
        db.collection(_sftpCredentialsCollection).doc(uid).get(),
        db.collection(_totpVaultCollection).doc(uid).get(),
      ]).timeout(const Duration(seconds: 6));

      return hasUserDataSnapshot(
        chatData: snaps[0].exists ? snaps[0].data() : null,
        sftpData: snaps[1].exists ? snaps[1].data() : null,
        totpData: snaps[2].exists ? snaps[2].data() : null,
      );
    } catch (_) {
      return false;
    }
  }

  static Future<void> signOut() async {
    if (!isInitialized) return;
    try {
      await FirebaseAuth.instance.signOut();
      _lastError = null;
    } catch (_) {}
  }

  static DocumentReference<Map<String, dynamic>>? _chatHistoryDoc() {
    final uid = currentUid;
    if (!isInitialized || uid == null || uid.isEmpty) return null;
    return FirebaseFirestore.instance
        .collection(_chatHistoryCollection)
        .doc(uid);
  }

  static DocumentReference<Map<String, dynamic>>? _sftpCredentialsDoc() {
    final uid = currentUid;
    if (!isInitialized || uid == null || uid.isEmpty) return null;
    return FirebaseFirestore.instance
        .collection(_sftpCredentialsCollection)
        .doc(uid);
  }

  // ---------------------------------------------------------------------------
  // Hermes Interactive Chat History (stored in its own separate document)
  // ---------------------------------------------------------------------------

  static List<Map<String, dynamic>> _compactChatSessionsForDoc(
    List<HermesSession> sessions,
  ) {
    // Exclude cron sessions (such as automated blog cron runs) so they never
    // bloat or mix with user chat history in Firebase.
    final chats = sessions
        .where((s) => !s.isCron && s.id.isNotEmpty && s.messages.isNotEmpty)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final encodedList = <Map<String, dynamic>>[];
    var approxBytes = 0;

    for (final s in chats.take(25)) {
      final compactMsgs = s.messages
          .map((m) {
            final clean = m.copyWith(isStreaming: false);
            final json = clean.toJson();
            final txt = json['text'] as String? ?? '';
            if (txt.length > 16000) {
              json['text'] = '${txt.substring(0, 16000)}…';
            }
            return json;
          })
          .toList()
          .reversed
          .take(50)
          .toList()
          .reversed
          .toList();

      final entry = {
        'id': s.id,
        'title': s.title,
        'model': s.model,
        'source': 'chat',
        'createdAt': s.createdAt.toIso8601String(),
        'updatedAt': s.updatedAt.toIso8601String(),
        'messages': compactMsgs,
      };
      final size = utf8.encode(jsonEncode(entry)).length;
      if (approxBytes + size > _maxChatDocBytes) break;
      encodedList.add(entry);
      approxBytes += size;
    }
    return encodedList;
  }

  static Future<void> saveHermesChatHistoryDocument(
    List<HermesSession> sessions,
  ) async {
    final doc = _chatHistoryDoc();
    final uid = currentUid;
    if (doc == null || uid == null) return;
    try {
      final compact = _compactChatSessionsForDoc(sessions);
      await doc.set({
        'ownerUid': uid,
        'type': 'hermes_chat_history',
        'sessionCount': compact.length,
        'sessions': compact,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _lastError = null;
      _lastSyncAt = DateTime.now();
    } catch (e) {
      _lastError = e.toString();
    }
  }

  static Future<List<HermesSession>> fetchHermesSessions() async {
    final doc = _chatHistoryDoc();
    if (doc == null) return const [];
    try {
      final snap = await doc.get();
      if (!snap.exists) return const [];
      final data = snap.data();
      final rawList = data?['sessions'];
      if (rawList is! List) return const [];
      final out = rawList
          .whereType<Map<String, dynamic>>()
          .map((m) => HermesSession.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.id.isNotEmpty && !s.isCron)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      _lastError = null;
      _lastSyncAt = DateTime.now();
      return out;
    } catch (e) {
      _lastError = e.toString();
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // SFTP Credentials (stored in its own separate document)
  // ---------------------------------------------------------------------------

  static Future<void> saveSftpCredentialsDocument(
    List<ConnectionConfig> configs,
  ) async {
    final doc = _sftpCredentialsDoc();
    final uid = currentUid;
    if (doc == null || uid == null) return;
    try {
      final serialized = configs
          .where((c) => c.id.isNotEmpty && c.host.isNotEmpty)
          .map((c) => c.toJson())
          .toList();
      await doc.set({
        'ownerUid': uid,
        'type': 'sftp_credentials',
        'profileCount': serialized.length,
        'profiles': serialized,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      _lastError = null;
      _lastSyncAt = DateTime.now();
    } catch (e) {
      _lastError = e.toString();
    }
  }

  static Future<List<ConnectionConfig>> fetchSftpCredentials() async {
    final doc = _sftpCredentialsDoc();
    if (doc == null) return const [];
    try {
      final snap = await doc.get();
      if (!snap.exists) return const [];
      final data = snap.data();
      final rawList = data?['profiles'];
      if (rawList is! List) return const [];
      final out = rawList
          .whereType<Map<String, dynamic>>()
          .map((m) => ConnectionConfig.fromJson(Map<String, dynamic>.from(m)))
          .where((c) => c.host.isNotEmpty)
          .toList();
      _lastError = null;
      _lastSyncAt = DateTime.now();
      return out;
    } catch (e) {
      _lastError = e.toString();
      return const [];
    }
  }
}
