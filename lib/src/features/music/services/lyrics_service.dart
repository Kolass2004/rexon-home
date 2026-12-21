import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/innertube_client.dart';

class MusicLyricsService {
  MusicLyricsService({InnertubeClient? innertube, Dio? dio})
      : _innertube = innertube ?? InnertubeClient(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              responseType: ResponseType.plain,
            ));

  final InnertubeClient _innertube;
  final Dio _dio;
  final Map<String, LyricsResult> _cache = {};

  Future<LyricsResult?> fetchLyrics(
    MusicTrack track, {
    String? lyricsBrowseId,
    String? lyricsParams,
  }) async {
    final cacheKey = '${track.id}:${track.title}:${track.artistText}';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final durationMs = track.durationSeconds * 1000;
    final cleanTitle = cleanTrackTitle(track.title);
    final cleanArtist = cleanTrackTitle(track.artistText);

    // 1. Exact YouTube videoId database (SimpMusic) for rich/synced lyrics
    final simp = await _trySimpMusic(track.id, durationMs);
    if (simp != null) {
      _cache[cacheKey] = simp;
      return simp;
    }

    // 2. BetterLyrics (word-timed Apple Music TTML) + LyricsPlus (multi-mirror karaoke) + LRCLIB in parallel race
    final results = await Future.wait([
      _tryBetterLyrics(cleanTitle, cleanArtist, durationMs, track.album),
      _tryLyricsPlus(cleanTitle, cleanArtist, durationMs, track.album),
      _tryLrcLib(cleanTitle, cleanArtist, track.durationSeconds),
    ]);

    for (final candidate in results) {
      if (candidate != null && candidate.isSynced && candidate.hasWordTiming) {
        _cache[cacheKey] = candidate;
        return candidate;
      }
    }
    for (final candidate in results) {
      if (candidate != null && candidate.isSynced) {
        _cache[cacheKey] = candidate;
        return candidate;
      }
    }
    for (final candidate in results) {
      if (candidate != null) {
        _cache[cacheKey] = candidate;
        return candidate;
      }
    }

    // 3. YouTube Music native lyrics fallback (timedLyricsData or plain shelf)
    final yt = await _tryYouTubeMusicLyrics(
      track.id,
      lyricsBrowseId: lyricsBrowseId,
      lyricsParams: lyricsParams,
    );
    if (yt != null) {
      _cache[cacheKey] = yt;
      return yt;
    }

    return null;
  }

  Future<LyricsResult?> _trySimpMusic(String videoId, int durationMs) async {
    if (videoId.isEmpty || videoId.startsWith('local_')) return null;
    try {
      final resp = await _dio.get<String>(
        'https://api-lyrics.simpmusic.org/v1/$videoId',
        options: Options(headers: {'User-Agent': 'RexonHome/2.0'}),
      );
      if (resp.data == null) return null;
      final map = jsonDecode(resp.data!) as Map<String, dynamic>;
      if (map['success'] != true) return null;
      final list = (map['data'] as List?) ?? const [];
      if (list.isEmpty) return null;
      final targetSec = durationMs ~/ 1000;
      Map<String, dynamic>? best;
      var bestDelta = 999999;
      for (final raw in list) {
        if (raw is! Map<String, dynamic>) continue;
        final dur = (raw['duration'] as num?)?.toInt() ?? targetSec;
        final delta = (dur - targetSec).abs();
        if (targetSec == 0 || delta <= 12) {
          if (delta < bestDelta) {
            bestDelta = delta;
            best = raw;
          }
        }
      }
      if (best == null) return null;
      final rich = best['richSyncLyrics'] as String?;
      if (rich != null && rich.trim().isNotEmpty) {
        final lines = parseEnhancedLrcLyrics(rich);
        if (lines.isNotEmpty) {
          return LyricsResult(source: 'SimpMusic (Word Sync)', lines: lines, isSynced: true);
        }
      }
      final synced = best['syncedLyrics'] as String?;
      if (synced != null && synced.trim().isNotEmpty) {
        final lines = parseLrcLyrics(synced);
        if (lines.isNotEmpty) {
          return LyricsResult(source: 'SimpMusic', lines: lines, isSynced: true);
        }
      }
      final plain = best['plainLyrics'] as String?;
      if (plain != null && plain.trim().isNotEmpty) {
        return LyricsResult(
          source: 'SimpMusic',
          lines: _plainToLines(plain),
          isSynced: false,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<LyricsResult?> _tryBetterLyrics(
    String title,
    String artist,
    int durationMs,
    String? album,
  ) async {
    try {
      final resp = await _dio.get<String>(
        'https://lyrics-api.boidu.dev/getLyrics',
        queryParameters: {
          's': title,
          'a': artist,
          if (durationMs > 0) 'd': '${durationMs ~/ 1000}',
          if (album != null && album.isNotEmpty) 'al': album,
        },
        options: Options(headers: {'User-Agent': 'RexonHome/2.0'}),
      );
      final body = resp.data;
      if (body == null || body.trim().isEmpty) return null;
      if (body.trimLeft().startsWith('{')) {
        final map = jsonDecode(body) as Map<String, dynamic>;
        final ttml = map['ttml'] as String?;
        if (ttml != null && ttml.contains('<p')) {
          final lines = parseTtmlLyrics(ttml);
          if (lines.isNotEmpty) {
            return LyricsResult(source: 'BetterLyrics', lines: lines, isSynced: true);
          }
        }
      } else if (body.contains('<tt') || body.contains('<p')) {
        final lines = parseTtmlLyrics(body);
        if (lines.isNotEmpty) {
          return LyricsResult(source: 'BetterLyrics', lines: lines, isSynced: true);
        }
      }
    } catch (_) {}
    return null;
  }

  Future<LyricsResult?> _tryLyricsPlus(
    String title,
    String artist,
    int durationMs,
    String? album,
  ) async {
    const mirrors = [
      'https://lyricsplus.atomix.one',
      'https://lyricsplus.prjktla.my.id',
      'https://lyricsplus-seven.vercel.app',
    ];
    for (final host in mirrors) {
      try {
        final resp = await _dio.get<String>(
          '$host/v2/lyrics/get',
          queryParameters: {
            'title': title,
            'artist': artist,
            if (durationMs > 0) 'duration': '${durationMs ~/ 1000}',
            if (album != null && album.isNotEmpty) 'album': album,
          },
          options: Options(
            headers: {'User-Agent': 'RexonHome/2.0'},
            receiveTimeout: const Duration(seconds: 5),
          ),
        );
        final raw = resp.data;
        if (raw == null || !raw.trimLeft().startsWith('{')) continue;
        final doc = jsonDecode(raw) as Map<String, dynamic>;
        final rawLines = doc['lyrics'] as List?;
        if (rawLines == null || rawLines.isEmpty) continue;
        final lines = <LyricLine>[];
        for (final entry in rawLines) {
          if (entry is! Map<String, dynamic>) continue;
          final tMs = (entry['time'] as num?)?.toInt() ?? 0;
          final durMs = (entry['duration'] as num?)?.toInt();
          final text = (entry['text'] as String?)?.trim() ?? '';
          if (text.isEmpty) continue;
          final syllabus = (entry['syllabus'] as List?) ?? const [];
          final words = <LyricWord>[];
          for (final w in syllabus) {
            if (w is! Map<String, dynamic>) continue;
            final wTime = (w['time'] as num?)?.toInt() ?? tMs;
            final wDur = (w['duration'] as num?)?.toInt() ?? 250;
            final wText = (w['text'] as String?) ?? '';
            if (wText.isNotEmpty) {
              words.add(LyricWord(timeMs: wTime, endMs: wTime + wDur, text: wText));
            }
          }
          lines.add(LyricLine(
            timeMs: tMs,
            text: text,
            sungUntilMs: durMs != null ? tMs + durMs : null,
            words: words,
          ));
        }
        if (lines.isNotEmpty) {
          lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
          return LyricsResult(
            source: 'LyricsPlus',
            lines: lines,
            isSynced: lines.any((l) => l.timeMs > 0),
          );
        }
      } catch (_) {}
    }
    return null;
  }

  Future<LyricsResult?> _tryLrcLib(
    String title,
    String artist,
    int durationSeconds,
  ) async {
    const headers = {'User-Agent': 'RexonHome/2.0 (https://rexonspace.in)'};
    try {
      final resp = await _dio.get<String>(
        'https://lrclib.net/api/get',
        queryParameters: {
          'track_name': title,
          'artist_name': artist,
          if (durationSeconds > 0) 'duration': '$durationSeconds',
        },
        options: Options(headers: headers),
      );
      if (resp.data != null) {
        final res = _parseLrcLibEntry(jsonDecode(resp.data!) as Map<String, dynamic>);
        if (res != null) return res;
      }
    } catch (_) {}

    try {
      final resp = await _dio.get<String>(
        'https://lrclib.net/api/search',
        queryParameters: {
          'track_name': title,
          'artist_name': artist,
        },
        options: Options(headers: headers),
      );
      if (resp.data == null) return null;
      final hits = (jsonDecode(resp.data!) as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
      if (hits.isEmpty) return null;
      hits.sort((a, b) {
        final aSync = (a['syncedLyrics'] as String?)?.isNotEmpty == true ? 0 : 1;
        final bSync = (b['syncedLyrics'] as String?)?.isNotEmpty == true ? 0 : 1;
        if (aSync != bSync) return aSync.compareTo(bSync);
        final aDur = ((a['duration'] as num?)?.toDouble() ?? 0) - durationSeconds;
        final bDur = ((b['duration'] as num?)?.toDouble() ?? 0) - durationSeconds;
        return aDur.abs().compareTo(bDur.abs());
      });
      return _parseLrcLibEntry(hits.first);
    } catch (_) {}
    return null;
  }

  LyricsResult? _parseLrcLibEntry(Map<String, dynamic> map) {
    final synced = map['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final lines = parseLrcLyrics(synced);
      if (lines.isNotEmpty) {
        return LyricsResult(source: 'LRCLIB', lines: lines, isSynced: true);
      }
    }
    final plain = map['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      return LyricsResult(source: 'LRCLIB', lines: _plainToLines(plain), isSynced: false);
    }
    return null;
  }

  Future<LyricsResult?> _tryYouTubeMusicLyrics(
    String videoId, {
    String? lyricsBrowseId,
    String? lyricsParams,
  }) async {
    try {
      var bid = lyricsBrowseId;
      var params = lyricsParams;
      if (bid == null) {
        final next = await _innertube.next(videoId: videoId);
        bid = next.lyricsBrowseId;
        params = next.lyricsParams;
      }
      if (bid == null) return null;

      final mobile = await _innertube.postMusic(
        'browse',
        mobileClient: true,
        anonymous: true,
        bodyExtras: {
          'browseId': bid,
          'params': ?params,
        },
      );
      final timed = _extractYtTimedLyrics(mobile);
      if (timed != null && timed.isNotEmpty) {
        return LyricsResult(source: 'YouTube Music', lines: timed, isSynced: true);
      }
      final plain = _extractYtPlainLyrics(mobile);
      if (plain != null && plain.isNotEmpty) {
        return LyricsResult(source: 'YouTube Music', lines: plain, isSynced: false);
      }
    } catch (_) {}
    return null;
  }

  List<LyricLine>? _extractYtTimedLyrics(Map<String, dynamic> doc) {
    final lines = <LyricLine>[];
    void walk(dynamic node) {
      if (node is Map) {
        if (node['timedLyricsData'] is List) {
          for (final item in node['timedLyricsData'] as List) {
            if (item is! Map) continue;
            final text = (item['lyricLine'] ?? '').toString().trim();
            final cue = item['cueRange'] as Map?;
            final start = int.tryParse((cue?['startTimeMilliseconds'] ?? '').toString());
            final end = int.tryParse((cue?['endTimeMilliseconds'] ?? '').toString());
            if (text.isNotEmpty && start != null) {
              lines.add(LyricLine(timeMs: start, text: text, sungUntilMs: end));
            }
          }
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final v in node) {
          walk(v);
        }
      }
    }
    walk(doc);
    if (lines.isEmpty) return null;
    lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
    return lines;
  }

  List<LyricLine>? _extractYtPlainLyrics(Map<String, dynamic> doc) {
    List<LyricLine>? found;
    void walk(dynamic node) {
      if (found != null) return;
      if (node is Map) {
        if (node['musicDescriptionShelfRenderer'] is Map) {
          final shelf = node['musicDescriptionShelfRenderer'] as Map;
          final runs = ((shelf['description'] as Map?)?['runs'] as List?) ?? const [];
          final text = runs.map((r) => (r as Map)['text']?.toString() ?? '').join();
          if (text.trim().isNotEmpty) {
            found = _plainToLines(text);
            return;
          }
        }
        for (final v in node.values) {
          walk(v);
        }
      } else if (node is List) {
        for (final v in node) {
          walk(v);
        }
      }
    }
    walk(doc);
    return found;
  }
}

String cleanTrackTitle(String input) {
  return input
      .replaceAll(RegExp(r'\s*\((?:Official|Music|Lyric|Audio|Video|Visualizer|HD|4K)[^)]*\)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\[(?:Official|Music|Lyric|Audio|Video|HD|4K)[^\]]*\]', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(feat\.[^)]*\)', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*ft\.[^\-|]+', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\|.*$'), '')
      .trim();
}

List<LyricLine> _plainToLines(String raw) => raw
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => LyricLine(timeMs: 0, text: l))
    .toList();

final RegExp _lrcStampRegex = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
final RegExp _wordStampRegex = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>');

int _stampToMs(Match m) {
  final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
  final secs = int.tryParse(m.group(2) ?? '0') ?? 0;
  final fracStr = m.group(3);
  int millis = 0;
  if (fracStr != null && fracStr.isNotEmpty) {
    final val = int.tryParse(fracStr) ?? 0;
    millis = switch (fracStr.length) {
      1 => val * 100,
      2 => val * 10,
      _ => val,
    };
  }
  return mins * 60000 + secs * 1000 + millis;
}

String _decodeHtmlEntities(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'");

List<LyricLine> parseLrcLyrics(String lrc) {
  final lines = <LyricLine>[];
  for (final rawLine in _decodeHtmlEntities(lrc).split('\n')) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) continue;
    final matches = _lrcStampRegex.allMatches(trimmed).toList();
    if (matches.isEmpty) continue;
    final content = trimmed.replaceAll(_lrcStampRegex, '').trim();
    for (final m in matches) {
      lines.add(LyricLine(
        timeMs: _stampToMs(m),
        text: content.isEmpty ? '♪' : content,
        isInstrumental: content.isEmpty,
      ));
    }
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

List<LyricLine> parseEnhancedLrcLyrics(String lrc) {
  final lines = <LyricLine>[];
  for (final rawLine in _decodeHtmlEntities(lrc).split('\n')) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) continue;
    final lineMatches = _lrcStampRegex.allMatches(trimmed).toList();
    if (lineMatches.isEmpty) continue;
    final body = trimmed.replaceAll(_lrcStampRegex, '').trim();
    final wordMatches = _wordStampRegex.allMatches(body).toList();
    if (wordMatches.isEmpty) {
      for (final m in lineMatches) {
        lines.add(LyricLine(
          timeMs: _stampToMs(m),
          text: body.isEmpty ? '♪' : body,
          isInstrumental: body.isEmpty,
        ));
      }
      continue;
    }

    final words = <LyricWord>[];
    final buf = StringBuffer();
    for (var i = 0; i < wordMatches.length; i++) {
      final startMs = _stampToMs(wordMatches[i]);
      final textStart = wordMatches[i].end;
      final textEnd = i + 1 < wordMatches.length ? wordMatches[i + 1].start : body.length;
      final endMs = i + 1 < wordMatches.length ? _stampToMs(wordMatches[i + 1]) : startMs + 600;
      final wText = body.substring(textStart, textEnd);
      if (wText.isNotEmpty) {
        buf.write(wText);
        words.add(LyricWord(timeMs: startMs, endMs: endMs, text: wText));
      }
    }
    final joined = buf.toString().trim();
    lines.add(LyricLine(
      timeMs: _stampToMs(lineMatches.first),
      text: joined.isEmpty ? '♪' : joined,
      words: words,
    ));
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

List<LyricLine> parseTtmlLyrics(String ttml) {
  final lines = <LyricLine>[];
  final pRegex = RegExp(
    r'<p[^>]*begin="([^"]+)"(?:[^>]*end="([^"]+)")?[^>]*>([\s\S]*?)</p>',
    caseSensitive: false,
  );
  final spanRegex = RegExp(
    r'<span[^>]*begin="([^"]+)"(?:[^>]*end="([^"]+)")?[^>]*>([\s\S]*?)</span>',
    caseSensitive: false,
  );

  for (final m in pRegex.allMatches(_decodeHtmlEntities(ttml))) {
    final startMs = _parseTtmlClock(m.group(1) ?? '0');
    final endMs = m.group(2) != null ? _parseTtmlClock(m.group(2)!) : null;
    final inner = m.group(3) ?? '';

    final words = <LyricWord>[];
    for (final s in spanRegex.allMatches(inner)) {
      final ws = _parseTtmlClock(s.group(1) ?? '0');
      final we = s.group(2) != null ? _parseTtmlClock(s.group(2)!) : ws + 300;
      final wTxt = (s.group(3) ?? '').replaceAll(RegExp(r'<[^>]+>'), '');
      if (wTxt.isNotEmpty) {
        words.add(LyricWord(timeMs: ws, endMs: we, text: '$wTxt '));
      }
    }
    final plainText = inner.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (plainText.isNotEmpty) {
      lines.add(LyricLine(
        timeMs: startMs,
        text: plainText,
        sungUntilMs: endMs,
        words: words,
      ));
    }
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

int _parseTtmlClock(String raw) {
  final t = raw.trim();
  if (t.endsWith('s')) {
    final secs = double.tryParse(t.substring(0, t.length - 1)) ?? 0;
    return (secs * 1000).round();
  }
  final parts = t.split(':');
  if (parts.length == 2) {
    final m = int.tryParse(parts[0]) ?? 0;
    final s = double.tryParse(parts[1]) ?? 0;
    return m * 60000 + (s * 1000).round();
  }
  if (parts.length == 3) {
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final s = double.tryParse(parts[2]) ?? 0;
    return h * 3600000 + m * 60000 + (s * 1000).round();
  }
  return 0;
}
