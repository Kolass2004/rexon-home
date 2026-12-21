import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/track_matcher.dart';

class JioSaavnStreamResult {
  final String url;
  final int bitrateKbps;
  final MusicTrack matchedTrack;

  const JioSaavnStreamResult({
    required this.url,
    required this.bitrateKbps,
    required this.matchedTrack,
  });
}

/// Pure-Dart implementation of BitChord's `JioSaavnService`.
/// Fetches 320 kbps / 160 kbps AAC `.mp4` streams via JioSaavn's public API and
/// decrypts `encrypted_media_url` using BitChord's exact DES-ECB key `"38346591"`.
class JioSaavnService {
  static const String _baseUrl = 'https://www.jiosaavn.com/api.php';
  static const String _desKey = '38346591';
  static const int minUsableKbps = 96;

  final Dio _dio;

  JioSaavnService({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 7),
              receiveTimeout: const Duration(seconds: 9),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
                'Accept': 'application/json, text/plain, */*',
              },
            ));

  Future<List<MusicTrack>> searchSongs(String query, {int count = 8}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final resp = await _dio.get<dynamic>(
      _baseUrl,
      queryParameters: {
        '__call': 'search.getResults',
        'q': trimmed,
        'p': '1',
        'n': '$count',
        '_format': 'json',
        '_marker': '0',
        'ctx': 'web6dot0',
        'api_version': '4',
      },
    );
    final raw = resp.data is String
        ? jsonDecode(resp.data as String)
        : resp.data;
    if (raw is! Map) return const [];
    final results = raw['results'];
    if (results is! List) return const [];

    final tracks = <MusicTrack>[];
    for (final item in results) {
      if (item is! Map) continue;
      final t = _parseSong(Map<String, dynamic>.from(item));
      if (t != null) tracks.add(t);
    }
    return tracks;
  }

  /// Resolves a matching JioSaavn stream URL for [target], or null if no
  /// safe match exists above [minUsableKbps].
  Future<JioSaavnStreamResult?> resolveBestForTrack(
    MusicTrack target, {
    int maxKbps = 320,
  }) async {
    if (maxKbps < minUsableKbps) return null;
    final queries = TrackMatcher.buildQueries(target);
    if (queries.isEmpty) return null;

    final rawMatches = <({int score, Map<String, dynamic> raw, MusicTrack track})>[];

    for (final q in queries) {
      try {
        final resp = await _dio.get<dynamic>(
          _baseUrl,
          queryParameters: {
            '__call': 'search.getResults',
            'q': q,
            'p': '1',
            'n': '10',
            '_format': 'json',
            '_marker': '0',
            'ctx': 'web6dot0',
            'api_version': '4',
          },
        );
        final decoded = resp.data is String
            ? jsonDecode(resp.data as String)
            : resp.data;
        if (decoded is! Map || decoded['results'] is! List) continue;
        for (final entry in decoded['results'] as List) {
          if (entry is! Map) continue;
          final map = Map<String, dynamic>.from(entry);
          final parsed = _parseSong(map);
          if (parsed == null) continue;
          final s = TrackMatcher.score(target, parsed);
          if (s != null) {
            rawMatches.add((score: s, raw: map, track: parsed));
          }
        }
        if (rawMatches.isNotEmpty) break;
      } catch (_) {}
    }

    if (rawMatches.isEmpty) return null;

    rawMatches.sort((a, b) => b.score.compareTo(a.score));
    final topScore = rawMatches.first.score;
    final topBucket =
        rawMatches.where((m) => (topScore - m.score).abs() <= 50).map((m) => m.track).toList();
    if (TrackMatcher.hasConflictingAlbums(topBucket, target)) {
      return null;
    }

    final best = rawMatches.first;
    final picked = selectBestSaavnStream(best.raw, maxKbps: maxKbps);
    if (picked == null || picked.bitrateKbps < minUsableKbps) {
      return null;
    }
    return JioSaavnStreamResult(
      url: picked.url,
      bitrateKbps: picked.bitrateKbps,
      matchedTrack: best.track,
    );
  }

  /// Selects the best usable stream from a raw JioSaavn song JSON object.
  /// Mirrors BitChord's `selectBestSaavnStream` rule:
  /// `_96` is expanded to `_320` ONLY when `more_info["320kbps"] == "true"`,
  /// or `_160` if `maxKbps < 320`. Never asks for `_320` blindly (avoids 403/404).
  static ({String url, int bitrateKbps})? selectBestSaavnStream(
    Map<String, dynamic> songJson, {
    int maxKbps = 320,
  }) {
    final moreInfo = songJson['more_info'] is Map
        ? Map<String, dynamic>.from(songJson['more_info'] as Map)
        : songJson;

    final encrypted = (moreInfo['encrypted_media_url'] ??
            songJson['encrypted_media_url'] ??
            '')
        .toString()
        .trim();
    if (encrypted.isEmpty) return null;

    final decrypted = decryptMediaUrl(encrypted);
    if (decrypted == null || !decrypted.startsWith('http')) return null;

    final has320 =
        (moreInfo['320kbps'] ?? songJson['320kbps'] ?? '').toString().toLowerCase() ==
            'true';

    final normalizedUrl = decrypted.replaceFirst('http://', 'https://');
    if (maxKbps >= 320 && has320 && normalizedUrl.contains('_96.')) {
      return (
        url: normalizedUrl.replaceFirst('_96.', '_320.'),
        bitrateKbps: 320,
      );
    }
    if (maxKbps >= 160 && normalizedUrl.contains('_96.')) {
      return (
        url: normalizedUrl.replaceFirst('_96.', '_160.'),
        bitrateKbps: 160,
      );
    }
    if (normalizedUrl.contains('_320.')) {
      return (url: normalizedUrl, bitrateKbps: 320);
    }
    if (normalizedUrl.contains('_160.')) {
      return (url: normalizedUrl, bitrateKbps: 160);
    }
    return (url: normalizedUrl, bitrateKbps: 96);
  }

  static MusicTrack? _parseSong(Map<String, dynamic> raw) {
    final id = (raw['id'] ?? '').toString().trim();
    final title = _unescapeHtml((raw['title'] ?? raw['song'] ?? '').toString());
    if (id.isEmpty || title.isEmpty) return null;

    final more = raw['more_info'] is Map
        ? Map<String, dynamic>.from(raw['more_info'] as Map)
        : const <String, dynamic>{};
    final artistMap = more['artistMap'] is Map
        ? Map<String, dynamic>.from(more['artistMap'] as Map)
        : const <String, dynamic>{};

    final artists = <String>[];
    final primaryArtists = artistMap['primary_artists'];
    if (primaryArtists is List) {
      for (final a in primaryArtists) {
        if (a is Map && a['name'] != null) {
          artists.add(_unescapeHtml(a['name'].toString()));
        }
      }
    }
    if (artists.isEmpty) {
      final subtitle = _unescapeHtml(
        (raw['subtitle'] ?? more['music'] ?? raw['primary_artists'] ?? '')
            .toString(),
      );
      if (subtitle.isNotEmpty) artists.add(subtitle);
    }

    final durationSec =
        int.tryParse((more['duration'] ?? raw['duration'] ?? '').toString()) ?? 0;
    final img = (raw['image'] ?? '')
        .toString()
        .replaceAll('150x150', '500x500')
        .replaceAll('50x50', '500x500')
        .replaceFirst('http://', 'https://');
    final album = _unescapeHtml((more['album'] ?? raw['album'] ?? '').toString());

    return MusicTrack(
      id: 'saavn_$id',
      title: title,
      artists: artists.isEmpty
          ? const [MusicArtistRef(name: 'Unknown Artist')]
          : artists.map((name) => MusicArtistRef(name: name)).toList(),
      album: album.isEmpty ? null : album,
      durationSeconds: durationSec,
      thumbnailUrl: img.isEmpty ? null : img,
    );
  }

  static String _unescapeHtml(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  /// Decrypts JioSaavn's Base64-encoded DES-ECB `encrypted_media_url`.
  static String? decryptMediaUrl(String base64Ciphertext) {
    try {
      final normalized = base64Ciphertext.trim();
      if (normalized.isEmpty) return null;
      final cipherBytes = base64Decode(normalized);
      if (cipherBytes.isEmpty || cipherBytes.length % 8 != 0) return null;
      final keyBytes = Uint8List.fromList(utf8.encode(_desKey));
      final plain = _DesEcb.decrypt(cipherBytes, keyBytes);
      return utf8.decode(plain, allowMalformed: false).trim();
    } catch (_) {
      return null;
    }
  }
}

/// Pure-Dart FIPS 46-3 single-DES ECB decryptor with PKCS#5/PKCS#7 unpadding.
class _DesEcb {
  static const List<int> _ip = [
    58, 50, 42, 34, 26, 18, 10, 2,
    60, 52, 44, 36, 28, 20, 12, 4,
    62, 54, 46, 38, 30, 22, 14, 6,
    64, 56, 48, 40, 32, 24, 16, 8,
    57, 49, 41, 33, 25, 17, 9, 1,
    59, 51, 43, 35, 27, 19, 11, 3,
    61, 53, 45, 37, 29, 21, 13, 5,
    63, 55, 47, 39, 31, 23, 15, 7,
  ];

  static const List<int> _fp = [
    40, 8, 48, 16, 56, 24, 64, 32,
    39, 7, 47, 15, 55, 23, 63, 31,
    38, 6, 46, 14, 54, 22, 62, 30,
    37, 5, 45, 13, 53, 21, 61, 29,
    36, 4, 44, 12, 52, 20, 60, 28,
    35, 3, 43, 11, 51, 19, 59, 27,
    34, 2, 42, 10, 50, 18, 58, 26,
    33, 1, 41, 9, 49, 17, 57, 25,
  ];

  static const List<int> _pc1 = [
    57, 49, 41, 33, 25, 17, 9,
    1, 58, 50, 42, 34, 26, 18,
    10, 2, 59, 51, 43, 35, 27,
    19, 11, 3, 60, 52, 44, 36,
    63, 55, 47, 39, 31, 23, 15,
    7, 62, 54, 46, 38, 30, 22,
    14, 6, 61, 53, 45, 37, 29,
    21, 13, 5, 28, 20, 12, 4,
  ];

  static const List<int> _pc2 = [
    14, 17, 11, 24, 1, 5,
    3, 28, 15, 6, 21, 10,
    23, 19, 12, 4, 26, 8,
    16, 7, 27, 20, 13, 2,
    41, 52, 31, 37, 47, 55,
    30, 40, 51, 45, 33, 48,
    44, 49, 39, 56, 34, 53,
    46, 42, 50, 36, 29, 32,
  ];

  static const List<int> _shifts = [
    1, 1, 2, 2, 2, 2, 2, 2,
    1, 2, 2, 2, 2, 2, 2, 1,
  ];

  static const List<int> _e = [
    32, 1, 2, 3, 4, 5,
    4, 5, 6, 7, 8, 9,
    8, 9, 10, 11, 12, 13,
    12, 13, 14, 15, 16, 17,
    16, 17, 18, 19, 20, 21,
    20, 21, 22, 23, 24, 25,
    24, 25, 26, 27, 28, 29,
    28, 29, 30, 31, 32, 1,
  ];

  static const List<int> _p = [
    16, 7, 20, 21, 29, 12, 28, 17,
    1, 15, 23, 26, 5, 18, 31, 10,
    2, 8, 24, 14, 32, 27, 3, 9,
    19, 13, 30, 6, 22, 11, 4, 25,
  ];

  static const List<List<int>> _sBoxes = [
    [
      14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
      0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
      4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
      15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
    ],
    [
      15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
      3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5,
      0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
      13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
    ],
    [
      10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
      13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
      13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
      1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
    ],
    [
      7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
      13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
      10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
      3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
    ],
    [
      2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
      14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
      4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
      11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
    ],
    [
      12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
      10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
      9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
      4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
    ],
    [
      4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
      13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
      1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
      6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
    ],
    [
      13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
      1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
      7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
      2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
    ],
  ];

  static Uint8List decrypt(Uint8List data, Uint8List key) {
    final subkeys = _generateSubkeys(key);
    final out = Uint8List(data.length);
    for (var offset = 0; offset < data.length; offset += 8) {
      var block = 0;
      for (var i = 0; i < 8; i++) {
        block = (block << 8) | data[offset + i];
      }
      final perm = _permute(block, _ip, 64);
      var left = (perm >>> 32) & 0xFFFFFFFF;
      var right = perm & 0xFFFFFFFF;

      // Decrypt uses subkeys in reverse order (15 down to 0).
      for (var round = 15; round >= 0; round--) {
        final f = _feistel(right, subkeys[round]);
        final nextRight = left ^ f;
        left = right;
        right = nextRight;
      }

      final combined = ((right & 0xFFFFFFFF) << 32) | (left & 0xFFFFFFFF);
      final finalBlock = _permute(combined, _fp, 64);
      for (var i = 0; i < 8; i++) {
        out[offset + 7 - i] = (finalBlock >>> (i * 8)) & 0xFF;
      }
    }

    // Remove PKCS#5/PKCS#7 padding
    final pad = out.last;
    if (pad < 1 || pad > 8 || pad > out.length) {
      throw const FormatException('Invalid DES PKCS5 padding');
    }
    for (var i = out.length - pad; i < out.length; i++) {
      if (out[i] != pad) {
        throw const FormatException('Corrupt DES PKCS5 padding');
      }
    }
    return Uint8List.sublistView(out, 0, out.length - pad);
  }

  static List<int> _generateSubkeys(Uint8List key) {
    var k64 = 0;
    for (var i = 0; i < 8; i++) {
      k64 = (k64 << 8) | key[i];
    }
    final k56 = _permute(k64, _pc1, 64);
    var c = (k56 >>> 28) & 0x0FFFFFFF;
    var d = k56 & 0x0FFFFFFF;
    final subkeys = List<int>.filled(16, 0);
    for (var round = 0; round < 16; round++) {
      final s = _shifts[round];
      c = ((c << s) | (c >>> (28 - s))) & 0x0FFFFFFF;
      d = ((d << s) | (d >>> (28 - s))) & 0x0FFFFFFF;
      subkeys[round] = _permute((c << 28) | d, _pc2, 56);
    }
    return subkeys;
  }

  static int _feistel(int right, int subkey) {
    final expanded = _permute(right & 0xFFFFFFFF, _e, 32) ^ subkey;
    var sOut = 0;
    for (var box = 0; box < 8; box++) {
      final shift = (7 - box) * 6;
      final six = (expanded >>> shift) & 0x3F;
      final row = ((six & 0x20) >>> 4) | (six & 0x01);
      final col = (six >>> 1) & 0x0F;
      sOut = (sOut << 4) | _sBoxes[box][row * 16 + col];
    }
    return _permute(sOut, _p, 32);
  }

  static int _permute(int input, List<int> table, int srcBits) {
    var out = 0;
    for (final pos in table) {
      out = (out << 1) | ((input >>> (srcBits - pos)) & 1);
    }
    return out;
  }
}
