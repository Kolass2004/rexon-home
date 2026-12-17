import 'dart:convert';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_crypto_service.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_firestore_service.dart';

class TotpState {
  final List<TotpAccount> accounts;
  final int encryptedCount;
  final bool loading;
  final bool syncing;
  final bool cloudConnected;
  final bool hasBackupPassphrase;
  final bool needsPassphraseUnlock;
  final DateTime? lastSyncedAt;
  final String? error;

  const TotpState({
    this.accounts = const [],
    this.encryptedCount = 0,
    this.loading = false,
    this.syncing = false,
    this.cloudConnected = false,
    this.hasBackupPassphrase = false,
    this.needsPassphraseUnlock = false,
    this.lastSyncedAt,
    this.error,
  });

  TotpState copyWith({
    List<TotpAccount>? accounts,
    int? encryptedCount,
    bool? loading,
    bool? syncing,
    bool? cloudConnected,
    bool? hasBackupPassphrase,
    bool? needsPassphraseUnlock,
    DateTime? lastSyncedAt,
    String? error,
    bool clearError = false,
  }) {
    return TotpState(
      accounts: accounts ?? this.accounts,
      encryptedCount: encryptedCount ?? this.encryptedCount,
      loading: loading ?? this.loading,
      syncing: syncing ?? this.syncing,
      cloudConnected: cloudConnected ?? this.cloudConnected,
      hasBackupPassphrase: hasBackupPassphrase ?? this.hasBackupPassphrase,
      needsPassphraseUnlock:
          needsPassphraseUnlock ?? this.needsPassphraseUnlock,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class TotpNotifier extends StateNotifier<TotpState> {
  static const _storage = FlutterSecureStorage();
  static const _dekKey = 'rexon_auth_vault_dek_v1';
  static const _wrappedDekKey = 'rexon_auth_vault_wrapped_dek_v1';
  static const _entriesKey = 'rexon_auth_vault_entries_v1';
  static const _deletedKey = 'rexon_auth_vault_deleted_v1';

  CloudTotpVaultSnapshot? _pendingCloudSnapshot;

  TotpNotifier() : super(const TotpState()) {
    loadSummary();
  }

  Future<void> loadSummary() async {
    try {
      final localEntries = await _readLocalEntries();
      final wrapped = await _readLocalWrappedDek();
      state = state.copyWith(
        encryptedCount: localEntries.length,
        hasBackupPassphrase: wrapped != null,
        cloudConnected: TotpFirestoreService.isAvailable,
      );
    } catch (_) {}
  }

  Future<String?> _ensureDek() async {
    var dek = await _storage.read(key: _dekKey);
    if (dek == null || dek.trim().isEmpty) {
      dek = TotpCryptoService.generateVaultKeyBase64();
      await _storage.write(key: _dekKey, value: dek);
    }
    return dek;
  }

  Future<List<EncryptedTotpEntry>> _readLocalEntries() async {
    final raw = await _storage.read(key: _entriesKey);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => EncryptedTotpEntry.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => e.id.isNotEmpty && e.ct.isNotEmpty)
        .toList();
  }

  Future<void> _writeLocalEntries(List<EncryptedTotpEntry> entries) async {
    await _storage.write(
      key: _entriesKey,
      value: jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }

  Future<Set<String>> _readLocalDeletedIds() async {
    final raw = await _storage.read(key: _deletedKey);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! List) return {};
    return decoded.whereType<String>().toSet();
  }

  Future<void> _writeLocalDeletedIds(Set<String> ids) async {
    await _storage.write(
      key: _deletedKey,
      value: jsonEncode(ids.take(200).toList()),
    );
  }

  Future<WrappedVaultKey?> _readLocalWrappedDek() async {
    final raw = await _storage.read(key: _wrappedDekKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    return WrappedVaultKey.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<void> _writeLocalWrappedDek(WrappedVaultKey wrapped) async {
    await _storage.write(
      key: _wrappedDekKey,
      value: jsonEncode(wrapped.toJson()),
    );
  }

  Future<List<TotpAccount>> _decryptEntries(
    List<EncryptedTotpEntry> entries,
    String dek,
  ) async {
    final out = <TotpAccount>[];
    for (final entry in entries) {
      try {
        out.add(
          await TotpCryptoService.decryptAccount(
            encrypted: entry,
            vaultKeyBase64: dek,
          ),
        );
      } catch (_) {}
    }
    out.sort((a, b) => a.displayTitle
        .toLowerCase()
        .compareTo(b.displayTitle.toLowerCase()));
    return out;
  }

  Future<void> unlockAndSync() async {
    state = state.copyWith(
      loading: true,
      syncing: TotpFirestoreService.isAvailable,
      cloudConnected: TotpFirestoreService.isAvailable,
      clearError: true,
    );

    try {
      final dek = await _storage.read(key: _dekKey);
      var localEntries = await _readLocalEntries();
      var localDeleted = await _readLocalDeletedIds();
      var localWrapped = await _readLocalWrappedDek();

      if (dek != null && dek.isNotEmpty) {
        final decryptedLocal = await _decryptEntries(localEntries, dek);
        state = state.copyWith(
          accounts: decryptedLocal,
          encryptedCount: localEntries.length,
          hasBackupPassphrase: localWrapped != null,
          needsPassphraseUnlock: false,
          loading: false,
        );
      }

      if (!TotpFirestoreService.isAvailable) {
        state = state.copyWith(
          loading: false,
          syncing: false,
          cloudConnected: false,
        );
        return;
      }

      final cloud = await TotpFirestoreService.fetchVault();
      if (cloud == null) {
        state = state.copyWith(loading: false, syncing: false);
        return;
      }

      // Fresh install / new device where cloud has a passphrase-wrapped vault key.
      if ((dek == null || dek.isEmpty) &&
          cloud.wrappedDek != null &&
          cloud.entries.isNotEmpty) {
        _pendingCloudSnapshot = cloud;
        await _writeLocalWrappedDek(cloud.wrappedDek!);
        state = state.copyWith(
          loading: false,
          syncing: false,
          cloudConnected: true,
          hasBackupPassphrase: true,
          needsPassphraseUnlock: true,
          encryptedCount: cloud.entries.length,
        );
        return;
      }

      final activeDek = await _ensureDek();
      if (activeDek == null) {
        state = state.copyWith(loading: false, syncing: false);
        return;
      }

      final mergedDeleted = <String>{...localDeleted, ...cloud.deletedIds};
      final byId = <String, EncryptedTotpEntry>{};

      for (final e in cloud.entries) {
        if (!mergedDeleted.contains(e.id)) {
          byId[e.id] = e;
        }
      }
      for (final e in localEntries) {
        if (mergedDeleted.contains(e.id)) continue;
        final existing = byId[e.id];
        if (existing == null || e.updatedAt.compareTo(existing.updatedAt) >= 0) {
          byId[e.id] = e;
        }
      }

      final mergedEntries = byId.values.toList();
      final effectiveWrapped = localWrapped ?? cloud.wrappedDek;
      if (effectiveWrapped != null && localWrapped == null) {
        await _writeLocalWrappedDek(effectiveWrapped);
      }

      await _writeLocalEntries(mergedEntries);
      await _writeLocalDeletedIds(mergedDeleted);

      final decrypted = await _decryptEntries(mergedEntries, activeDek);
      await TotpFirestoreService.saveVault(
        entries: mergedEntries,
        deletedIds: mergedDeleted,
        wrappedDek: effectiveWrapped,
      );

      state = state.copyWith(
        accounts: decrypted,
        encryptedCount: mergedEntries.length,
        hasBackupPassphrase: effectiveWrapped != null,
        needsPassphraseUnlock: false,
        loading: false,
        syncing: false,
        cloudConnected: true,
        lastSyncedAt: DateTime.now(),
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        loading: false,
        syncing: false,
        error: 'Cloud sync error: $e',
      );
    }
  }

  Future<bool> unlockCloudWithPassphrase(String passphrase) async {
    final cloud = _pendingCloudSnapshot ?? await TotpFirestoreService.fetchVault();
    final wrapped = cloud?.wrappedDek ?? await _readLocalWrappedDek();
    if (wrapped == null) {
      state = state.copyWith(error: 'No backup passphrase metadata found');
      return false;
    }

    state = state.copyWith(syncing: true, clearError: true);
    try {
      final dek = await TotpCryptoService.unwrapVaultKey(
        wrapped: wrapped,
        passphrase: passphrase,
      );
      await _storage.write(key: _dekKey, value: dek);
      await _writeLocalWrappedDek(wrapped);
      if (cloud != null) {
        await _writeLocalEntries(cloud.entries);
        await _writeLocalDeletedIds(cloud.deletedIds);
      }
      _pendingCloudSnapshot = null;
      await unlockAndSync();
      return true;
    } catch (_) {
      state = state.copyWith(
        syncing: false,
        error: 'Incorrect backup passphrase',
      );
      return false;
    }
  }

  Future<void> setBackupPassphrase(String passphrase) async {
    final dek = await _ensureDek();
    if (dek == null) return;
    state = state.copyWith(syncing: true, clearError: true);
    try {
      final wrapped = await TotpCryptoService.wrapVaultKey(
        vaultKeyBase64: dek,
        passphrase: passphrase,
      );
      await _writeLocalWrappedDek(wrapped);
      final entries = await _readLocalEntries();
      final deleted = await _readLocalDeletedIds();
      if (TotpFirestoreService.isAvailable) {
        await TotpFirestoreService.saveVault(
          entries: entries,
          deletedIds: deleted,
          wrappedDek: wrapped,
        );
      }
      state = state.copyWith(
        hasBackupPassphrase: true,
        syncing: false,
        lastSyncedAt:
            TotpFirestoreService.isAvailable ? DateTime.now() : state.lastSyncedAt,
      );
    } catch (e) {
      state = state.copyWith(
        syncing: false,
        error: 'Failed to save backup passphrase: $e',
      );
    }
  }

  Future<void> addOrUpdateAccount(TotpAccount account) async {
    final dek = await _ensureDek();
    if (dek == null) return;

    final now = DateTime.now().toUtc();
    final updatedAccount = account.copyWith(
      id: account.id.isEmpty ? TotpAccount.generateId() : account.id,
      secret: TotpAccount.normalizeSecret(account.secret),
      updatedAt: now,
    );

    final encrypted = await TotpCryptoService.encryptAccount(
      account: updatedAccount,
      vaultKeyBase64: dek,
    );

    final localEntries = await _readLocalEntries();
    final nextEntries = [
      for (final e in localEntries)
        if (e.id != updatedAccount.id) e,
      encrypted,
    ];
    final deleted = await _readLocalDeletedIds();
    deleted.remove(updatedAccount.id);

    await _writeLocalEntries(nextEntries);
    await _writeLocalDeletedIds(deleted);

    final nextAccounts = [
      for (final a in state.accounts)
        if (a.id != updatedAccount.id) a,
      updatedAccount,
    ]..sort((a, b) => a.displayTitle
        .toLowerCase()
        .compareTo(b.displayTitle.toLowerCase()));

    state = state.copyWith(
      accounts: nextAccounts,
      encryptedCount: nextEntries.length,
      needsPassphraseUnlock: false,
      clearError: true,
    );

    await _pushToCloud(nextEntries, deleted);
  }

  Future<({int added, int skippedDuplicates})> importAccounts(
    List<TotpAccount> incoming,
  ) async {
    if (incoming.isEmpty) {
      return (added: 0, skippedDuplicates: 0);
    }
    final dek = await _ensureDek();
    if (dek == null) {
      return (added: 0, skippedDuplicates: 0);
    }

    String dedupKey(TotpAccount a) =>
        '${TotpAccount.normalizeSecret(a.secret)}|${a.issuer.trim().toLowerCase()}|${a.accountName.trim().toLowerCase()}';

    final existingKeys = state.accounts.map(dedupKey).toSet();
    final localEntries = await _readLocalEntries();
    final byId = {for (final e in localEntries) e.id: e};
    final deleted = await _readLocalDeletedIds();
    final addedAccounts = <TotpAccount>[];
    var skippedDuplicates = 0;
    final now = DateTime.now().toUtc();

    for (final raw in incoming) {
      final normalized = raw.copyWith(
        id: raw.id.isEmpty ? TotpAccount.generateId() : raw.id,
        secret: TotpAccount.normalizeSecret(raw.secret),
        updatedAt: now,
      );
      final key = dedupKey(normalized);
      if (existingKeys.contains(key)) {
        skippedDuplicates++;
        continue;
      }
      existingKeys.add(key);

      final encrypted = await TotpCryptoService.encryptAccount(
        account: normalized,
        vaultKeyBase64: dek,
      );
      byId[normalized.id] = encrypted;
      deleted.remove(normalized.id);
      addedAccounts.add(normalized);
    }

    if (addedAccounts.isEmpty) {
      return (added: 0, skippedDuplicates: skippedDuplicates);
    }

    final nextEntries = byId.values.toList();
    await _writeLocalEntries(nextEntries);
    await _writeLocalDeletedIds(deleted);

    final nextAccounts = [...state.accounts, ...addedAccounts]
      ..sort((a, b) =>
          a.displayTitle.toLowerCase().compareTo(b.displayTitle.toLowerCase()));

    state = state.copyWith(
      accounts: nextAccounts,
      encryptedCount: nextEntries.length,
      needsPassphraseUnlock: false,
      clearError: true,
    );

    await _pushToCloud(nextEntries, deleted);
    return (added: addedAccounts.length, skippedDuplicates: skippedDuplicates);
  }

  Future<void> deleteAccount(String id) async {
    final localEntries = await _readLocalEntries();
    final nextEntries = localEntries.where((e) => e.id != id).toList();
    final deleted = await _readLocalDeletedIds()..add(id);

    await _writeLocalEntries(nextEntries);
    await _writeLocalDeletedIds(deleted);

    final nextAccounts = state.accounts.where((a) => a.id != id).toList();
    state = state.copyWith(
      accounts: nextAccounts,
      encryptedCount: nextEntries.length,
      clearError: true,
    );

    await _pushToCloud(nextEntries, deleted);
  }

  Future<void> _pushToCloud(
    List<EncryptedTotpEntry> entries,
    Set<String> deleted,
  ) async {
    if (!TotpFirestoreService.isAvailable) return;
    state = state.copyWith(syncing: true);
    try {
      final wrapped = await _readLocalWrappedDek();
      await TotpFirestoreService.saveVault(
        entries: entries,
        deletedIds: deleted,
        wrappedDek: wrapped,
      );
      state = state.copyWith(
        syncing: false,
        cloudConnected: true,
        lastSyncedAt: DateTime.now(),
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(
        syncing: false,
        error: 'Saved locally, Firebase sync failed: $e',
      );
    }
  }
}

final totpProvider = StateNotifierProvider<TotpNotifier, TotpState>((ref) {
  return TotpNotifier();
});

