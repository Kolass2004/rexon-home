import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';

class ConnectionConfig {
  final String id;
  final String label;
  final String host;
  final int port;
  final String username;
  final String password;
  final DateTime lastConnected;

  ConnectionConfig({
    required this.id,
    required this.label,
    required this.host,
    this.port = 22,
    required this.username,
    required this.password,
    DateTime? lastConnected,
  }) : lastConnected = lastConnected ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'host': host,
        'port': port,
        'username': username,
        'password': password,
        'lastConnected': lastConnected.toIso8601String(),
      };

  factory ConnectionConfig.fromJson(Map<String, dynamic> json) {
    return ConnectionConfig(
      id: (json['id'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      host: (json['host'] as String?) ?? '',
      port: (json['port'] as num?)?.toInt() ?? 22,
      username: (json['username'] as String?) ?? '',
      password: (json['password'] as String?) ?? '',
      lastConnected: json['lastConnected'] != null
          ? (DateTime.tryParse(json['lastConnected'] as String) ??
              DateTime.now())
          : DateTime.now(),
    );
  }
}

class CredentialStorage {
  static const _storage = FlutterSecureStorage();
  static const _savedConnectionsKey = 'sftp_saved_connections';

  /// Save or update a connection profile securely (local + Firebase).
  static Future<void> saveConnection(ConnectionConfig config) async {
    final connections = await getSavedConnections();
    final index = connections.indexWhere(
      (c) =>
          c.id == config.id ||
          (c.host == config.host && c.username == config.username),
    );
    if (index >= 0) {
      connections[index] = config;
    } else {
      connections.add(config);
    }
    final raw = jsonEncode(connections.map((c) => c.toJson()).toList());
    await _storage.write(key: _savedConnectionsKey, value: raw);
    await FirebaseSyncService.saveSftpCredentialsDocument(connections);
  }

  /// Retrieve all saved connections from local secure storage.
  static Future<List<ConnectionConfig>> getSavedConnections() async {
    final raw = await _storage.read(key: _savedConnectionsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => ConnectionConfig.fromJson(e as Map<String, dynamic>))
          .where((c) => c.host.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Pull remote credentials from Firebase, merge with local profiles,
  /// and push any local-only credentials back to Firebase.
  static Future<List<ConnectionConfig>> syncWithFirebase() async {
    final local = await getSavedConnections();
    final remote = await FirebaseSyncService.fetchSftpCredentials();

    if (remote.isEmpty) {
      if (local.isNotEmpty) {
        await FirebaseSyncService.saveSftpCredentialsDocument(local);
      }
      return local;
    }

    final mergedMap = <String, ConnectionConfig>{};
    for (final c in local) {
      mergedMap[c.id] = c;
    }
    var needPush = false;
    for (final r in remote) {
      final existing = mergedMap[r.id];
      if (existing == null || r.lastConnected.isAfter(existing.lastConnected)) {
        mergedMap[r.id] = r;
      } else if (existing.lastConnected.isAfter(r.lastConnected)) {
        needPush = true;
      }
    }
    for (final c in local) {
      if (!remote.any((r) => r.id == c.id)) {
        needPush = true;
        break;
      }
    }

    final merged = mergedMap.values.toList()
      ..sort((a, b) => b.lastConnected.compareTo(a.lastConnected));
    final raw = jsonEncode(merged.map((c) => c.toJson()).toList());
    await _storage.write(key: _savedConnectionsKey, value: raw);

    if (needPush) {
      await FirebaseSyncService.saveSftpCredentialsDocument(merged);
    }
    return merged;
  }

  /// Remove a saved connection locally and in Firebase.
  static Future<void> deleteConnection(String id) async {
    final connections = await getSavedConnections();
    connections.removeWhere((c) => c.id == id);
    final raw = jsonEncode(connections.map((c) => c.toJson()).toList());
    await _storage.write(key: _savedConnectionsKey, value: raw);
    await FirebaseSyncService.saveSftpCredentialsDocument(connections);
  }
}

