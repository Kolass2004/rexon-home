import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';

const String kYtMusicOrigin = 'https://music.youtube.com';
const String kYoutubeOrigin = 'https://www.youtube.com';
const String kYtMusicLoginUrl =
    'https://accounts.google.com/ServiceLogin?ltmpl=music&service=youtube&passive=true&continue=https%3A%2F%2Fmusic.youtube.com%2F';

const List<String> _kSapisidNames = [
  'SAPISID',
  '__Secure-3PAPISID',
  '__Secure-1PAPISID',
];

String? extractSapisidFromCookie(String? cookieHeader) {
  if (cookieHeader == null || cookieHeader.trim().isEmpty) return null;
  final jar = <String, String>{};
  for (final rawEntry in cookieHeader.split(';')) {
    final eq = rawEntry.indexOf('=');
    if (eq <= 0) continue;
    final name = rawEntry.substring(0, eq).trim();
    final value = rawEntry.substring(eq + 1).trim();
    if (name.isNotEmpty && value.isNotEmpty) {
      jar[name] = value;
    }
  }
  for (final key in _kSapisidNames) {
    final value = jar[key];
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

bool hasSapisidCookie(String? cookieHeader) =>
    extractSapisidFromCookie(cookieHeader) != null;

String computeSapisidHash(
  String sapisid, {
  String origin = kYtMusicOrigin,
  int? timestampSeconds,
}) {
  final ts = timestampSeconds ?? (DateTime.now().millisecondsSinceEpoch ~/ 1000);
  final bytes = utf8.encode('$ts $sapisid $origin');
  final digest = sha1.convert(bytes).toString();
  return 'SAPISIDHASH ${ts}_$digest';
}

String? normalizeDataSyncId(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final bar = trimmed.indexOf('||');
  if (bar >= 0) {
    final first = trimmed.substring(0, bar).trim();
    final second = trimmed.substring(bar + 2).trim();
    return first.isNotEmpty ? first : (second.isNotEmpty ? second : null);
  }
  return trimmed;
}

class LocalAudioScanItem {
  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final String path;
  final int size;
  final String mimeType;

  const LocalAudioScanItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    required this.path,
    required this.size,
    required this.mimeType,
  });

  MusicTrack toTrack() => MusicTrack(
        id: id,
        title: title,
        artists: [MusicArtistRef(name: artist)],
        album: album,
        durationSeconds: (durationMs / 1000).round(),
        localPath: path,
      );
}

class YtMusicAuthService {
  YtMusicAuthService._();

  static const _channel = MethodChannel('rexon_home/music');
  static const _storage = FlutterSecureStorage();
  static const _sessionsKey = 'music_yt_sessions_v1';
  static const _activeIdKey = 'music_yt_active_id_v1';

  static Future<String> getNativeWebViewCookies([
    String url = kYtMusicOrigin,
  ]) async {
    try {
      final res = await _channel.invokeMethod<String>('getCookies', {'url': url});
      return res ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> clearNativeWebViewCookies() async {
    try {
      await _channel.invokeMethod('clearCookies');
    } catch (_) {}
  }

  static Future<List<LocalAudioScanItem>> scanLocalAudio() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('scanLocalAudio');
      if (raw == null) return const [];
      return raw.whereType<Map>().map((m) {
        return LocalAudioScanItem(
          id: (m['id'] ?? '').toString(),
          title: (m['title'] ?? 'Audio').toString(),
          artist: (m['artist'] ?? 'Unknown Artist').toString(),
          album: (m['album'] ?? 'Device Storage').toString(),
          durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
          path: (m['path'] ?? '').toString(),
          size: (m['size'] as num?)?.toInt() ?? 0,
          mimeType: (m['mimeType'] ?? 'audio/mpeg').toString(),
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<({List<MusicAccountSession> sessions, String? activeId})>
      loadSessions() async {
    try {
      final raw = await _storage.read(key: _sessionsKey);
      final activeId = await _storage.read(key: _activeIdKey);
      if (raw == null || raw.isEmpty) {
        return (sessions: <MusicAccountSession>[], activeId: null);
      }
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(MusicAccountSession.fromJson)
          .where((s) => hasSapisidCookie(s.cookie))
          .toList();
      final resolvedActive = list.any((s) => s.id == activeId)
          ? activeId
          : (list.isNotEmpty ? list.first.id : null);
      return (sessions: list, activeId: resolvedActive);
    } catch (_) {
      return (sessions: <MusicAccountSession>[], activeId: null);
    }
  }

  static Future<void> saveSessions(
    List<MusicAccountSession> sessions,
    String? activeId,
  ) async {
    try {
      await _storage.write(
        key: _sessionsKey,
        value: jsonEncode(sessions.map((s) => s.toJson()).toList()),
      );
      if (activeId != null) {
        await _storage.write(key: _activeIdKey, value: activeId);
      } else {
        await _storage.delete(key: _activeIdKey);
      }
    } catch (_) {}
  }

  static Future<void> clearAll() async {
    await clearNativeWebViewCookies();
    try {
      await _storage.delete(key: _sessionsKey);
      await _storage.delete(key: _activeIdKey);
    } catch (_) {}
  }
}

