import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/innertube_client.dart';

class MusicLyricsService {
  MusicLyricsService({InnertubeClient? innertube, Dio? dio})
      : _innertube = innertube ?? InnertubeClient(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 7),
              receiveTimeout: const Duration(seconds: 9),
              responseType: ResponseType.plain,
              validateStatus: (code) => code != null && code >= 200 && code < 400,
            ));

  final InnertubeClient _innertube;
  final Dio _dio;

  // Per-track cache of results for every source already asked.
  final Map<String, Map<MusicLyricsSource, LyricsResult?>> _trackResults = {};
  final Map<String, String> _knownIsrcs = {};

  Map<MusicLyricsSource, LyricsProviderStatus> knownStatesForTrack(String trackId) {
    final map = _trackResults[trackId];
    if (map == null) return const {};
    return {
      for (final e in map.entries)
        e.key: e.value != null
            ? LyricsProviderStatus.found
            : LyricsProviderStatus.notFound,
    };
  }

  LyricsResult? cachedResultFor(String trackId, MusicLyricsSource source) =>
      _trackResults[trackId]?[source];

  void clearCache() {
    _trackResults.clear();
    _knownIsrcs.clear();
  }

  Future<LyricsResult?> fetchLyrics(
    MusicTrack track, {
    String? lyricsBrowseId,
    String? lyricsParams,
    List<MusicLyricsSource>? order,
    Set<MusicLyricsSource>? enabledSources,
    bool prioritizeSyllableSync = false,
    void Function(MusicLyricsSource source)? onSourceStarted,
    void Function(MusicLyricsSource source, LyricsResult? result)? onSourceResult,
  }) async {
    final enabled = enabledSources ?? MusicLyricsSource.values.toSet();
    final ordered = (order ?? MusicLyricsSource.values)
        .where(enabled.contains)
        .toList();
    if (ordered.isEmpty) return null;

    final trackId = track.id;
    final perTrack = _trackResults.putIfAbsent(trackId, () => {});
    final durationMs = track.durationSeconds * 1000;
    final searchTitle = cleanTrackTitle(track.title);
    final searchArtist = cleanArtistName(track.artistText);

    // 1. Recording identification via BiniLyrics (max 2.5s) if BiniLyrics is enabled
    // and we don't already know the track's ISRC.
    _BiniHit? biniHit;
    var isrc = _knownIsrcs[trackId];
    if (isrc == null && ordered.contains(MusicLyricsSource.biniLyrics)) {
      biniHit = await _identifyBini(
        searchTitle,
        searchArtist,
        durationMs,
        track.album,
      ).timeout(const Duration(milliseconds: 2500), onTimeout: () => null);
      if (biniHit?.isrc != null && biniHit!.isrc!.isNotEmpty) {
        isrc = biniHit.isrc;
        _knownIsrcs[trackId] = isrc!;
      }
    }

    // Shared in-flight URL fetcher (BiniLyrics & lrc.red point at the exact same TTML URL).
    final sharedDocs = <String, Future<String?>>{};
    Future<String?> getSharedDoc(String url) =>
        sharedDocs.putIfAbsent(url, () => _httpGet(url));

    // 2. Ask enabled providers concurrently (except Genius web scraper which starts lazily).
    final futures = <MusicLyricsSource, Future<LyricsResult?>>{};
    for (final src in ordered) {
      if (perTrack.containsKey(src)) {
        futures[src] = Future.value(perTrack[src]);
        continue;
      }
      if (src == MusicLyricsSource.genius) {
        // Handled lazily below only if synced/regular providers miss.
        continue;
      }
      onSourceStarted?.call(src);
      futures[src] = _fetchOne(
        src,
        track: track,
        searchTitle: searchTitle,
        searchArtist: searchArtist,
        durationMs: durationMs,
        isrc: isrc,
        biniHit: biniHit,
        getDoc: getSharedDoc,
        lyricsBrowseId: lyricsBrowseId,
        lyricsParams: lyricsParams,
      ).then((res) {
        perTrack[src] = res;
        onSourceResult?.call(src, res);
        return res;
      }).catchError((_) {
        perTrack[src] = null;
        onSourceResult?.call(src, null);
        return null;
      });
    }

    // 3. Pick in user's exact priority order matching BitChord's pick() semantics.
    LyricsResult? lineSyncedFallback;
    LyricsResult? plainFallback;

    for (final src in ordered) {
      if (src == MusicLyricsSource.genius) {
        if (lineSyncedFallback != null || plainFallback != null) continue;
        if (perTrack.containsKey(src)) {
          plainFallback ??= perTrack[src];
          continue;
        }
        onSourceStarted?.call(src);
        final gRes = await _fetchOne(
          src,
          track: track,
          searchTitle: searchTitle,
          searchArtist: searchArtist,
          durationMs: durationMs,
          isrc: isrc,
          biniHit: biniHit,
          getDoc: getSharedDoc,
        ).catchError((_) => null);
        perTrack[src] = gRes;
        onSourceResult?.call(src, gRes);
        if (gRes != null) {
          return gRes;
        }
        continue;
      }

      final found = await futures[src];
      if (found == null || found.lines.isEmpty) continue;
      if (found.hasWordTiming) return found;
      if (found.isSynced) {
        if (!prioritizeSyllableSync) return found;
        lineSyncedFallback ??= found;
      } else {
        plainFallback ??= found;
      }
    }

    return lineSyncedFallback ?? plainFallback;
  }

  /// Fetches (or returns cached) lyrics from one specific provider selected by user.
  Future<LyricsResult?> fetchFromSource(
    MusicTrack track,
    MusicLyricsSource source, {
    String? lyricsBrowseId,
    String? lyricsParams,
  }) async {
    final perTrack = _trackResults.putIfAbsent(track.id, () => {});
    if (perTrack.containsKey(source)) {
      return perTrack[source];
    }

    final durationMs = track.durationSeconds * 1000;
    final searchTitle = cleanTrackTitle(track.title);
    final searchArtist = cleanArtistName(track.artistText);
    final sharedDocs = <String, Future<String?>>{};
    Future<String?> getSharedDoc(String url) =>
        sharedDocs.putIfAbsent(url, () => _httpGet(url));

    final res = await _fetchOne(
      source,
      track: track,
      searchTitle: searchTitle,
      searchArtist: searchArtist,
      durationMs: durationMs,
      isrc: _knownIsrcs[track.id],
      getDoc: getSharedDoc,
      lyricsBrowseId: lyricsBrowseId,
      lyricsParams: lyricsParams,
    ).catchError((_) => null);

    perTrack[source] = res;
    return res;
  }

  Future<LyricsResult?> _fetchOne(
    MusicLyricsSource src, {
    required MusicTrack track,
    required String searchTitle,
    required String searchArtist,
    required int durationMs,
    String? isrc,
    _BiniHit? biniHit,
    required Future<String?> Function(String url) getDoc,
    String? lyricsBrowseId,
    String? lyricsParams,
  }) async {
    final result = switch (src) {
      MusicLyricsSource.lrcRed => await _tryLrcRed(
          searchTitle,
          searchArtist,
          durationMs,
          isrc: isrc,
          getDoc: getDoc,
        ),
      MusicLyricsSource.biniLyrics => await _tryBiniLyrics(
          track.id,
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
          hit: biniHit,
          isrc: isrc,
          getDoc: getDoc,
        ),
      MusicLyricsSource.betterLyrics => await _tryBetterLyrics(
          src,
          'https://lyrics-api.boidu.dev/getLyrics',
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
        ),
      MusicLyricsSource.betterLyricsPortato => await _tryBetterLyrics(
          src,
          'https://lyrics-api.boidu.dev/qq/getLyrics',
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
        ),
      MusicLyricsSource.lyricsPlus => await _tryLyricsPlus(
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
          isrc: isrc,
        ),
      MusicLyricsSource.simpMusic => await _trySimpMusic(track.id, durationMs),
      MusicLyricsSource.unison => await _tryUnison(
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
        ),
      MusicLyricsSource.youtubeTranscript =>
        await _tryYouTubeTranscript(track.id),
      MusicLyricsSource.youtubeMusic => await _tryYouTubeMusicLyrics(
          track.id,
          lyricsBrowseId: lyricsBrowseId,
          lyricsParams: lyricsParams,
        ),
      MusicLyricsSource.kugou => await _tryKuGou(
          searchTitle,
          searchArtist,
          durationMs,
          track.album,
        ),
      MusicLyricsSource.lrclib => await _tryLrcLib(
          searchTitle,
          searchArtist,
          track.durationSeconds,
        ),
      MusicLyricsSource.genius =>
        await _tryGenius(searchTitle, searchArtist),
    };

    if (result == null || _isInstrumentalNotice(result.lines)) {
      return null;
    }
    return result;
  }

  Future<String?> _httpGet(
    String url, {
    Map<String, dynamic>? query,
    String userAgent = 'RexonHome/2.0',
    Duration? timeout,
  }) async {
    try {
      final resp = await _dio.get<String>(
        url,
        queryParameters: query,
        options: Options(
          headers: {'User-Agent': userAgent},
          receiveTimeout: timeout ?? const Duration(seconds: 7),
        ),
      );
      final data = resp.data;
      if (data == null || data.trim().isEmpty) return null;
      return data;
    } catch (_) {
      return null;
    }
  }

  // ── 1. lrc.red ─────────────────────────────────────────────────────────────

  static final RegExp _isrcRegex = RegExp(r'^[A-Z]{2}[A-Z0-9]{3}\d{7}$');

  String? _lrcRedDocUrl(String isrc) {
    final clean = isrc.trim().toUpperCase();
    return _isrcRegex.hasMatch(clean) ? 'https://lrc.red/s/$clean.ttml' : null;
  }

  Future<LyricsResult?> _tryLrcRed(
    String title,
    String artist,
    int durationMs, {
    String? isrc,
    required Future<String?> Function(String url) getDoc,
  }) async {
    final knownUrl = isrc != null ? _lrcRedDocUrl(isrc) : null;
    if (knownUrl != null) {
      final ttml = await getDoc(knownUrl);
      if (ttml != null) {
        final lines = parseTtmlLyrics(ttml);
        if (lines.isNotEmpty) {
          return LyricsResult(
            source: MusicLyricsSource.lrcRed.label,
            sourceType: MusicLyricsSource.lrcRed,
            lines: lines,
            isSynced: lines.any((l) => l.timeMs > 0),
          );
        }
      }
    }

    final body = await _httpGet(
      'https://lrc.red/search.json',
      query: {'q': '$title $artist'.trim()},
    );
    if (body == null) return null;
    try {
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final rawHits = (decoded['hits'] as List?) ?? const [];
      final hits = rawHits
          .whereType<Map<String, dynamic>>()
          .map((m) => _LrcRedCandidate(
                isrc: m['isrc']?.toString(),
                title: m['title']?.toString(),
                artist: m['artist']?.toString(),
                durationSec: (m['duration'] as num?)?.toDouble(),
              ))
          .toList();
      final best = _pickBestCandidate(hits, title, artist, durationMs);
      final docUrl = best?.isrc != null ? _lrcRedDocUrl(best!.isrc!) : null;
      if (docUrl == null || docUrl == knownUrl) return null;
      final ttml = await getDoc(docUrl);
      if (ttml == null) return null;
      final lines = parseTtmlLyrics(ttml);
      if (lines.isEmpty) return null;
      return LyricsResult(
        source: MusicLyricsSource.lrcRed.label,
        sourceType: MusicLyricsSource.lrcRed,
        lines: lines,
        isSynced: lines.any((l) => l.timeMs > 0),
      );
    } catch (_) {
      return null;
    }
  }

  // ── 2. BiniLyrics ──────────────────────────────────────────────────────────

  Future<_BiniHit?> _identifyBini(
    String title,
    String artist,
    int durationMs,
    String? album, {
    String? isrc,
  }) async {
    final query = <String, dynamic>{};
    if (isrc != null && isrc.trim().isNotEmpty) {
      query['isrc'] = isrc.trim();
    } else {
      query['track'] = title;
      query['artist'] = artist;
      if (album != null && album.trim().isNotEmpty) query['album'] = album;
      if (durationMs > 0) query['duration'] = '${durationMs ~/ 1000}';
    }
    final body = await _httpGet(
      'https://lyrics-api.binimum.org/',
      query: query,
    );
    if (body == null) return null;
    try {
      final map = jsonDecode(body) as Map<String, dynamic>;
      final results = ((map['results'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (results.isEmpty) return null;
      Map<String, dynamic>? chosen;
      if (isrc != null && isrc.trim().isNotEmpty) {
        chosen = results.first;
      } else {
        final candidates = results
            .map((m) => _LrcRedCandidate(
                  isrc: m['isrc']?.toString(),
                  title: m['track_name']?.toString(),
                  artist: m['artist_name']?.toString(),
                  durationSec: (m['duration'] as num?)?.toDouble(),
                  payload: m,
                ))
            .toList();
        chosen = _pickBestCandidate(candidates, title, artist, durationMs)?.payload;
      }
      if (chosen == null) return null;
      return _BiniHit(
        isrc: chosen['isrc']?.toString(),
        lyricsUrl: chosen['lyricsUrl']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<LyricsResult?> _tryBiniLyrics(
    String videoId,
    String title,
    String artist,
    int durationMs,
    String? album, {
    _BiniHit? hit,
    String? isrc,
    required Future<String?> Function(String url) getDoc,
  }) async {
    final resolved =
        hit ?? await _identifyBini(title, artist, durationMs, album, isrc: isrc);
    if (resolved?.lyricsUrl == null || resolved!.lyricsUrl!.isEmpty) {
      return null;
    }
    if (resolved.isrc != null && resolved.isrc!.isNotEmpty) {
      _knownIsrcs[videoId] = resolved.isrc!;
    }
    final ttml = await getDoc(resolved.lyricsUrl!);
    if (ttml == null) return null;
    final lines = parseTtmlLyrics(ttml);
    if (lines.isEmpty) return null;
    return LyricsResult(
      source: MusicLyricsSource.biniLyrics.label,
      sourceType: MusicLyricsSource.biniLyrics,
      lines: lines,
      isSynced: lines.any((l) => l.timeMs > 0),
    );
  }

  // ── 3 & 4. BetterLyrics & BetterLyrics Portato ─────────────────────────────

  Future<LyricsResult?> _tryBetterLyrics(
    MusicLyricsSource source,
    String endpoint,
    String title,
    String artist,
    int durationMs,
    String? album,
  ) async {
    final body = await _httpGet(
      endpoint,
      query: {
        's': title,
        'a': artist,
        if (durationMs > 0) 'd': '${durationMs ~/ 1000}',
        if (album != null && album.trim().isNotEmpty) 'al': album,
      },
    );
    if (body == null) return null;
    final parsed = _parseProviderBody(body);
    if (parsed == null || parsed.isEmpty) return null;
    return LyricsResult(
      source: source.label,
      sourceType: source,
      lines: parsed,
      isSynced: parsed.any((l) => l.timeMs > 0),
    );
  }

  // ── 5. LyricsPlus ──────────────────────────────────────────────────────────

  Future<LyricsResult?> _tryLyricsPlus(
    String title,
    String artist,
    int durationMs,
    String? album, {
    String? isrc,
  }) async {
    const mirrors = [
      'https://lyricsplus.atomix.one',
      'https://lyricsplus.prjktla.my.id',
      'https://lyricsplus-seven.vercel.app',
    ];
    for (final host in mirrors) {
      final raw = await _httpGet(
        '$host/v2/lyrics/get',
        query: {
          'title': title,
          'artist': artist,
          if (durationMs > 0) 'duration': '${durationMs ~/ 1000}',
          if (album != null && album.isNotEmpty) 'album': album,
          if (isrc != null && isrc.isNotEmpty) 'isrc': isrc,
        },
        timeout: const Duration(seconds: 5),
      );
      if (raw == null || !raw.trimLeft().startsWith('{')) continue;
      try {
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
            source: MusicLyricsSource.lyricsPlus.label,
            sourceType: MusicLyricsSource.lyricsPlus,
            lines: lines,
            isSynced: lines.any((l) => l.timeMs > 0),
          );
        }
      } catch (_) {}
    }
    return null;
  }

  // ── 6. SimpMusic ───────────────────────────────────────────────────────────

  Future<LyricsResult?> _trySimpMusic(String videoId, int durationMs) async {
    if (videoId.isEmpty || videoId.startsWith('local_')) return null;
    final raw = await _httpGet('https://api-lyrics.simpmusic.org/v1/$videoId');
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['success'] != true) return null;
      final list = (map['data'] as List?) ?? const [];
      if (list.isEmpty) return null;
      final targetSec = durationMs ~/ 1000;
      Map<String, dynamic>? best;
      var bestDelta = 999999;
      for (final rawItem in list) {
        if (rawItem is! Map<String, dynamic>) continue;
        final dur = (rawItem['duration'] as num?)?.toInt() ?? targetSec;
        final delta = (dur - targetSec).abs();
        if (targetSec == 0 || delta <= 12) {
          if (delta < bestDelta) {
            bestDelta = delta;
            best = rawItem;
          }
        }
      }
      if (best == null) return null;
      final rich = best['richSyncLyrics'] as String?;
      if (rich != null && rich.trim().isNotEmpty) {
        final lines = parseEnhancedLrcLyrics(rich);
        if (lines.isNotEmpty) {
          return LyricsResult(
            source: MusicLyricsSource.simpMusic.label,
            sourceType: MusicLyricsSource.simpMusic,
            lines: lines,
            isSynced: true,
          );
        }
      }
      final synced = best['syncedLyrics'] as String?;
      if (synced != null && synced.trim().isNotEmpty) {
        final lines = parseLrcLyrics(synced);
        if (lines.isNotEmpty) {
          return LyricsResult(
            source: MusicLyricsSource.simpMusic.label,
            sourceType: MusicLyricsSource.simpMusic,
            lines: lines,
            isSynced: true,
          );
        }
      }
      final plain = best['plainLyrics'] as String?;
      if (plain != null && plain.trim().isNotEmpty) {
        return LyricsResult(
          source: MusicLyricsSource.simpMusic.label,
          sourceType: MusicLyricsSource.simpMusic,
          lines: _plainToLines(plain),
          isSynced: false,
        );
      }
    } catch (_) {}
    return null;
  }

  // ── 7. Unison ──────────────────────────────────────────────────────────────

  Future<LyricsResult?> _tryUnison(
    String title,
    String artist,
    int durationMs,
    String? album,
  ) async {
    final raw = await _httpGet(
      'https://unison.boidu.dev/lyrics',
      query: {
        'song': title,
        'artist': artist,
        if (album != null && album.trim().isNotEmpty) 'album': album,
        if (durationMs > 0) 'duration': '${durationMs ~/ 1000}',
      },
    );
    if (raw == null) return null;
    try {
      final doc = jsonDecode(raw) as Map<String, dynamic>;
      if (doc['success'] != true) return null;
      final data = doc['data'] as Map<String, dynamic>?;
      final text = data?['lyrics']?.toString();
      if (text == null || text.trim().isEmpty) return null;
      final format = data?['format']?.toString().toLowerCase() ?? '';
      final syncType = data?['syncType']?.toString().toLowerCase() ?? '';
      List<LyricLine> lines;
      if (format == 'ttml') {
        lines = parseTtmlLyrics(text);
      } else if (syncType == 'plain') {
        lines = _plainToLines(text);
      } else {
        final enhanced = parseEnhancedLrcLyrics(text);
        lines = enhanced.any((l) => l.words.isNotEmpty)
            ? enhanced
            : parseLrcLyrics(text);
        if (lines.isEmpty) lines = _plainToLines(text);
      }
      if (lines.isEmpty) return null;
      return LyricsResult(
        source: MusicLyricsSource.unison.label,
        sourceType: MusicLyricsSource.unison,
        lines: lines,
        isSynced: lines.any((l) => l.timeMs > 0),
      );
    } catch (_) {
      return null;
    }
  }

  // ── 8. YouTube captions (Transcript) ───────────────────────────────────────

  static final RegExp _ytIdRegex = RegExp(r'^[A-Za-z0-9_-]{11}$');

  Future<LyricsResult?> _tryYouTubeTranscript(String videoId) async {
    if (!_ytIdRegex.hasMatch(videoId)) return null;
    try {
      final doc = await _innertube.fetchTranscript(videoId);
      final lines = <LyricLine>[];
      void walk(dynamic node) {
        if (node is Map) {
          final cue = node['transcriptCueRenderer'];
          if (cue is Map) {
            final start =
                int.tryParse((cue['startOffsetMs'] ?? '').toString());
            final rawText = _collectYtRuns(cue['cue'])
                .replaceAll(RegExp(r'^[\s\n♪]+|[\s\n♪]+$'), '');
            if (start != null && rawText.isNotEmpty) {
              lines.add(LyricLine(timeMs: start, text: rawText));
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
      return LyricsResult(
        source: MusicLyricsSource.youtubeTranscript.label,
        sourceType: MusicLyricsSource.youtubeTranscript,
        lines: lines,
        isSynced: true,
      );
    } catch (_) {
      return null;
    }
  }

  // ── 9. YouTube Music ───────────────────────────────────────────────────────

  Future<LyricsResult?> _tryYouTubeMusicLyrics(
    String videoId, {
    String? lyricsBrowseId,
    String? lyricsParams,
  }) async {
    if (!_ytIdRegex.hasMatch(videoId)) return null;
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
        return LyricsResult(
          source: MusicLyricsSource.youtubeMusic.label,
          sourceType: MusicLyricsSource.youtubeMusic,
          lines: timed,
          isSynced: true,
        );
      }
      final plain = _extractYtPlainLyrics(mobile);
      if (plain != null && plain.isNotEmpty) {
        return LyricsResult(
          source: MusicLyricsSource.youtubeMusic.label,
          sourceType: MusicLyricsSource.youtubeMusic,
          lines: plain,
          isSynced: false,
        );
      }
    } catch (_) {}
    return null;
  }

  String _collectYtRuns(dynamic node) {
    if (node is Map) {
      if (node['text'] is String) return node['text'] as String;
      if (node['simpleText'] is String) return node['simpleText'] as String;
      return node.values.map(_collectYtRuns).join();
    }
    if (node is List) return node.map(_collectYtRuns).join();
    return '';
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

  // ── 10. KuGou ──────────────────────────────────────────────────────────────

  Future<LyricsResult?> _tryKuGou(
    String title,
    String artist,
    int durationMs,
    String? album,
  ) async {
    String stripP(String s) {
      final out = s.replaceAll(RegExp(r'[(（].*?[)）]'), '').trim();
      return out.isEmpty ? s : out;
    }
    final keywordBuf = StringBuffer()
      ..write(stripP(title))
      ..write(' - ')
      ..write(stripP(artist));
    if (album != null && album.trim().isNotEmpty) {
      keywordBuf
        ..write(' ')
        ..write(album);
    }
    final keyword = keywordBuf.toString();
    final targetSec = durationMs ~/ 1000;

    Map<String, dynamic>? winningCandidate;

    // Step 1: Song search -> hash within +/-8s tolerance
    final songResp = await _httpGet(
      'https://mobileservice.kugou.com/api/v3/search/song',
      query: {
        'version': '9108',
        'plat': '0',
        'pagesize': '8',
        'showtype': '0',
        'keyword': keyword,
      },
    );
    if (songResp != null) {
      try {
        final decoded = jsonDecode(songResp) as Map<String, dynamic>;
        final infoList = ((decoded['data'] as Map?)?['info'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .where((it) {
                  final dur = (it['duration'] as num?)?.toInt() ?? -1;
                  return targetSec <= 0 || (dur - targetSec).abs() <= 8;
                })
                .toList() ??
            [];
        infoList.sort((a, b) {
          final da = ((a['duration'] as num?)?.toInt() ?? 0) - targetSec;
          final db = ((b['duration'] as num?)?.toInt() ?? 0) - targetSec;
          return da.abs().compareTo(db.abs());
        });
        for (final song in infoList) {
          final hash = song['hash']?.toString();
          if (hash == null || hash.isEmpty) continue;
          final cands = await _kugouSearchLyrics(hash: hash);
          if (cands.isNotEmpty) {
            winningCandidate = cands.first;
            break;
          }
        }
      } catch (_) {}
    }

    // Step 2: Direct keyword fallback
    if (winningCandidate == null) {
      final cands = await _kugouSearchLyrics(
        keyword: keyword,
        durationMs: durationMs > 0 ? durationMs : null,
      );
      if (cands.isNotEmpty) winningCandidate = cands.first;
    }

    if (winningCandidate == null) return null;
    final id = winningCandidate['id']?.toString();
    final accessKey = winningCandidate['accesskey']?.toString();
    if (id == null || accessKey == null) return null;

    // Step 3: Download & base64-decode LRC
    final dlRaw = await _httpGet(
      'https://lyrics.kugou.com/download',
      query: {
        'fmt': 'lrc',
        'charset': 'utf8',
        'client': 'pc',
        'ver': '1',
        'id': id,
        'accesskey': accessKey,
      },
    );
    if (dlRaw == null) return null;
    try {
      final dlJson = jsonDecode(dlRaw) as Map<String, dynamic>;
      final contentB64 = dlJson['content']?.toString() ?? '';
      if (contentB64.isEmpty) return null;
      final lrc = utf8.decode(base64.decode(contentB64.trim()));
      final cleaned = _stripKuGouCredits(lrc);
      if (cleaned.isEmpty) return null;
      final lines = parseLrcLyrics(cleaned);
      if (lines.isEmpty) return null;
      return LyricsResult(
        source: MusicLyricsSource.kugou.label,
        sourceType: MusicLyricsSource.kugou,
        lines: lines,
        isSynced: true,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _kugouSearchLyrics({
    String? hash,
    String? keyword,
    int? durationMs,
  }) async {
    final query = <String, dynamic>{
      'ver': '1',
      'man': 'yes',
      'client': 'pc',
    };
    if (hash != null) {
      query['hash'] = hash;
    } else if (keyword != null) {
      query['keyword'] = keyword;
      if (durationMs != null && durationMs > 0) {
        query['duration'] = '$durationMs';
      }
    }
    final raw = await _httpGet('https://lyrics.kugou.com/search', query: query);
    if (raw == null) return const [];
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return ((map['candidates'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  String _stripKuGouCredits(String raw) {
    final stamped = RegExp(r'^\[\d{2}:\d{2}\.\d{2,3}].*');
    final credit = RegExp(r'.+][^\[]+[:：].+');
    final lines = raw
        .split('\n')
        .map((l) => l.trim())
        .where(stamped.hasMatch)
        .toList();
    if (lines.isEmpty) return '';
    var headCut = 0;
    final headLimit = lines.length < 30 ? lines.length - 1 : 29;
    for (var i = headLimit; i >= 0; i--) {
      if (credit.hasMatch(lines[i])) {
        headCut = i + 1;
        break;
      }
    }
    var body = lines.sublist(headCut);
    if (body.isEmpty) return '';
    var tailCut = 0;
    final tailLimit = body.length < 30 ? body.length - 1 : 29;
    for (var i = 0; i <= tailLimit; i++) {
      if (credit.hasMatch(body[body.length - 1 - i])) {
        tailCut = i + 1;
        break;
      }
    }
    if (tailCut > 0) {
      body = body.sublist(0, body.length - tailCut);
    }
    return body.join('\n');
  }

  // ── 11. LRCLIB ─────────────────────────────────────────────────────────────

  Future<LyricsResult?> _tryLrcLib(
    String title,
    String artist,
    int durationSeconds,
  ) async {
    const ua = 'RexonHome/2.0 (https://rexonspace.in)';
    final exact = await _httpGet(
      'https://lrclib.net/api/get',
      userAgent: ua,
      query: {
        'track_name': title,
        'artist_name': artist,
        if (durationSeconds > 0) 'duration': '$durationSeconds',
      },
    );
    if (exact != null) {
      try {
        final parsed = _parseLrcLibEntry(jsonDecode(exact) as Map<String, dynamic>);
        if (parsed != null) return parsed;
      } catch (_) {}
    }

    final search = await _httpGet(
      'https://lrclib.net/api/search',
      userAgent: ua,
      query: {
        'track_name': title,
        'artist_name': artist,
      },
    );
    if (search == null) return null;
    try {
      final hits = (jsonDecode(search) as List?)
              ?.whereType<Map<String, dynamic>>()
              .toList() ??
          const [];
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
    } catch (_) {
      return null;
    }
  }

  LyricsResult? _parseLrcLibEntry(Map<String, dynamic> map) {
    final synced = map['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final lines = parseLrcLyrics(synced);
      if (lines.isNotEmpty) {
        return LyricsResult(
          source: MusicLyricsSource.lrclib.label,
          sourceType: MusicLyricsSource.lrclib,
          lines: lines,
          isSynced: true,
        );
      }
    }
    final plain = map['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      return LyricsResult(
        source: MusicLyricsSource.lrclib.label,
        sourceType: MusicLyricsSource.lrclib,
        lines: _plainToLines(plain),
        isSynced: false,
      );
    }
    return null;
  }

  // ── 12. Genius ─────────────────────────────────────────────────────────────

  Future<LyricsResult?> _tryGenius(String title, String artist) async {
    // Plain UA required — Cloudflare challenges browser-like TLS vs UA mismatches.
    const ua = 'RexonHome';
    String clean(String s) => s
        .replaceAll(RegExp(r'[♪♫★☆【】《》「」~_]'), ' ')
        .replaceAll(
          RegExp(
            r'\s*[(\[]\s*(?:from|feat\.?|ft\.?|featuring|with|prod\.?|produced by|official|lyrical|video|audio|remix|music video|visualizer|mv|hd|4k|hq|full song)[^)\]]*[)\]]',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final cTitle = clean(title);
    final cArtist = clean(artist);
    final queries = <String>{
      if (cArtist.isNotEmpty && cTitle.isNotEmpty) '$cArtist $cTitle',
      if (cTitle.isNotEmpty) cTitle,
    };

    String? songUrl;
    for (final q in queries) {
      final raw = await _httpGet(
        'https://genius.com/api/search/multi',
        query: {'q': q},
        userAgent: ua,
        timeout: const Duration(seconds: 6),
      );
      if (raw == null) continue;
      try {
        final root = jsonDecode(raw) as Map<String, dynamic>;
        final sections = ((root['response'] as Map?)?['sections'] as List?) ?? const [];
        for (final sec in sections) {
          if (sec is! Map || sec['type'] != 'song') continue;
          final hits = (sec['hits'] as List?) ?? const [];
          songUrl = _bestGeniusUrl(hits, cTitle, cArtist);
          if (songUrl != null) break;
        }
        if (songUrl != null) break;
      } catch (_) {}
    }

    if (songUrl == null) return null;
    final html = await _httpGet(
      songUrl,
      userAgent: ua,
      timeout: const Duration(seconds: 8),
    );
    if (html == null) return null;
    final lines = parseGeniusHtml(html);
    if (lines.isEmpty) return null;
    return LyricsResult(
      source: MusicLyricsSource.genius.label,
      sourceType: MusicLyricsSource.genius,
      lines: lines,
      isSynced: false,
    );
  }

  String? _bestGeniusUrl(List<dynamic> hits, String targetTitle, String targetArtist) {
    final normT = targetTitle.toLowerCase();
    final normA = targetArtist.toLowerCase();
    String? bestUrl;
    var bestScore = 0;

    for (final raw in hits) {
      final item = (raw is Map ? raw['result'] : null) as Map?;
      if (item == null) continue;
      final title = (item['title'] ?? '').toString().toLowerCase();
      final artist = (item['artist_names'] ?? '').toString().toLowerCase();
      final url = item['url']?.toString();
      final path = (item['path'] ?? '').toString().toLowerCase();
      if (url == null || url.isEmpty) continue;

      final titleMatches =
          normT.isNotEmpty && (title == normT || title.contains(normT) || normT.contains(title));
      final artistMatches =
          normA.isNotEmpty && (artist == normA || artist.contains(normA) || normA.contains(artist));
      if (!titleMatches && !artistMatches) continue;

      var score = 0;
      if (title == normT) {
        score += 50;
      } else if (titleMatches) {
        score += 25;
      }
      if (artist == normA) {
        score += 40;
      } else if (artistMatches) {
        score += 20;
      }
      if (path.contains('translation') && !normT.contains('translation')) score -= 30;
      if (path.contains('tracklist') || path.contains('album-art')) score -= 50;
      if (score > bestScore) {
        bestScore = score;
        bestUrl = url;
      }
    }
    return bestUrl;
  }

  // ── Shared Matching / Parsing Helpers ──────────────────────────────────────

  static final RegExp _instrumentalNoticeRegex = RegExp(r'纯音乐.*欣赏');
  bool _isInstrumentalNotice(List<LyricLine> lines) {
    final sung = lines.map((l) => l.text.trim()).where((t) => t.isNotEmpty).toList();
    return sung.isNotEmpty && sung.every(_instrumentalNoticeRegex.hasMatch);
  }

  List<LyricLine>? _parseProviderBody(String raw) {
    var content = _unwrapProviderJson(raw);
    if (content == null || content.isEmpty) return null;
    if (content.toLowerCase().contains('&lt;tt')) {
      content = _decodeHtmlEntities(content);
    }
    List<LyricLine> lines;
    if (RegExp(r'<tt(?:\s|>)', caseSensitive: false).hasMatch(content) ||
        content.toLowerCase().contains('http://www.w3.org/ns/ttml')) {
      lines = parseTtmlLyrics(content);
    } else if (_looksLikeKaraokeLrc(content)) {
      lines = parseKaraokeLrcLyrics(content);
    } else if (content.trimLeft().startsWith('<')) {
      lines = const [];
    } else {
      final enhanced = parseEnhancedLrcLyrics(content);
      lines = enhanced.any((l) => l.words.isNotEmpty)
          ? enhanced
          : parseLrcLyrics(content);
      if (lines.isEmpty) lines = _plainToLines(content);
    }
    return lines.any((l) => l.text.trim().isNotEmpty) ? lines : null;
  }

  String? _unwrapProviderJson(String raw) {
    var v = raw.replaceAll('\uFEFF', '').trim();
    if (v.startsWith('```')) {
      final rows = v.split('\n');
      if (rows.length >= 2) {
        v = rows.sublist(1, rows.last.trim() == '```' ? rows.length - 1 : rows.length).join('\n').trim();
      }
    }
    if (v.isEmpty) return null;
    if (!v.startsWith('{') && !v.startsWith('[')) return v;
    try {
      return _extractJsonLyricString(jsonDecode(v))?.trim();
    } catch (_) {
      return v;
    }
  }

  String? _extractJsonLyricString(dynamic node) {
    if (node == null) return null;
    if (node is String) {
      final t = node.trim();
      if (t.startsWith('{') || t.startsWith('[')) {
        try {
          return _extractJsonLyricString(jsonDecode(t)) ?? t;
        } catch (_) {
          return t;
        }
      }
      return t.isEmpty ? null : t;
    }
    if (node is List) {
      final joined = node.map(_extractJsonLyricString).whereType<String>().join('\n');
      return joined.trim().isEmpty ? null : joined;
    }
    if (node is Map) {
      if (node['isError'] == true || node['ok'] == false) return null;
      const keys = [
        'ttml', 'ttmlContent', 'lyrics', 'lrc', 'content', 'text',
        'plainLyrics', 'syncedLyrics', 'line', 'lines', 'lyric',
        'data', 'result', 'response',
      ];
      for (final k in keys) {
        if (node[k] != null) {
          final found = _extractJsonLyricString(node[k]);
          if (found != null && found.isNotEmpty) return found;
        }
      }
      if (node['metadata'] is Map) return _extractJsonLyricString(node['metadata']);
      if (node['words'] != null) return _extractJsonLyricString(node['words']);
    }
    return null;
  }

  _LrcRedCandidate? _pickBestCandidate(
    List<_LrcRedCandidate> hits,
    String title,
    String artist,
    int durationMs,
  ) {
    final wantedTitle = _coreOf(title);
    final wantedVersion = _versionOf(title);
    final wantedArtists = _artistsOf(artist);
    final targetSec = durationMs / 1000.0;

    _LrcRedCandidate? best;
    var bestDelta = 999999.0;

    for (final hit in hits) {
      final name = hit.title;
      final isrc = hit.isrc;
      if (name == null || isrc == null || _lrcRedDocUrl(isrc) == null) continue;
      if (_coreOf(name) != wantedTitle) continue;
      if (!_setsEqual(_versionOf(name), wantedVersion)) continue;
      final hitArtists = _artistsOf(hit.artist ?? '');
      if (wantedArtists.isNotEmpty &&
          !hitArtists.any(wantedArtists.contains)) {
        continue;
      }
      final delta = (durationMs > 0 && hit.durationSec != null)
          ? (hit.durationSec! - targetSec).abs()
          : 0.0;
      if (delta > 3.5) continue;
      if (delta < bestDelta) {
        bestDelta = delta;
        best = hit;
      }
    }
    return best;
  }

  static final RegExp _bracketed = RegExp(r'[(\[][^)\]]*[)\]]');
  static final RegExp _artistSep = RegExp(
    r'\s*(?:,|&|;|/|\s+and\s+|\s+x\s+|\s+with\s+|\s+feat\.?\s+|\s+ft\.?\s+)\s*',
    caseSensitive: false,
  );
  static const Set<String> _versionWords = {
    'live', 'remix', 'remixed', 'mix', 'acoustic', 'unplugged', 'instrumental',
    'karaoke', 'cappella', 'acapella', 'demo', 'edit', 'version', 'cover',
    'sped', 'slowed', 'reverb', 'nightcore', 'lofi', 'orchestral', 'extended',
  };

  String _coreOf(String title) {
    final stripped = title.replaceAll(_bracketed, ' ').split(' - ').first;
    final norm = _norm(stripped);
    return norm.isEmpty ? _norm(title) : norm;
  }

  Set<String> _versionOf(String title) {
    final extras = [
      ..._bracketed.allMatches(title).map((m) => m.group(0) ?? ''),
      if (title.contains(' - ')) title.substring(title.indexOf(' - ') + 3),
    ].join(' ');
    return _norm(extras)
        .split(' ')
        .where(_versionWords.contains)
        .toSet();
  }

  Set<String> _artistsOf(String artist) =>
      artist.split(_artistSep).map(_norm).where((s) => s.isNotEmpty).toSet();

  String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  bool _setsEqual(Set<String> a, Set<String> b) =>
      a.length == b.length && a.every(b.contains);
}

class _BiniHit {
  final String? isrc;
  final String? lyricsUrl;
  const _BiniHit({this.isrc, this.lyricsUrl});
}

class _LrcRedCandidate {
  final String? isrc;
  final String? title;
  final String? artist;
  final double? durationSec;
  final Map<String, dynamic>? payload;

  const _LrcRedCandidate({
    this.isrc,
    this.title,
    this.artist,
    this.durationSec,
    this.payload,
  });
}

String cleanTrackTitle(String input) {
  return input
      .replaceAll(RegExp(r'\s*[(\[]\s*(?:feat|ft|featuring|with)\b[^)\]]*[)\]]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s+(?:feat|ft|featuring)\.?\s+.*$', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s*[(\[]\s*(?:official\s*)?(?:music\s*)?(?:video|audio|visuali[sz]er|lyrics?\s*video|lyrics?|m/?v|hd|hq|4k|full\s*song)\s*[)\]]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s*[(\[]\s*official\s*[)\]]', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s*\|.*$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'[\s,\-–—]+$'), '')
      .trim();
}

String cleanArtistName(String input) =>
    input.replaceFirst(RegExp(r'\s*-\s*Topic$'), '').trim();

List<LyricLine> _plainToLines(String raw) => raw
    .split('\n')
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .map((l) => LyricLine(timeMs: 0, text: l))
    .toList();

List<LyricLine> parseGeniusHtml(String html) {
  final blocks = <String>[];
  final startRegex = RegExp(r'<div[^>]+data-lyrics-container="true"[^>]*>', caseSensitive: false);
  for (final m in startRegex.allMatches(html)) {
    var depth = 1;
    var cursor = m.end;
    final tagRegex = RegExp(r'<(/?)div\b[^>]*>', caseSensitive: false);
    for (final tm in tagRegex.allMatches(html, cursor)) {
      if (tm.group(1) == '/') {
        depth--;
        if (depth == 0) {
          blocks.add(html.substring(m.end, tm.start));
          break;
        }
      } else {
        depth++;
      }
    }
  }
  if (blocks.isEmpty) return const [];

  var combined = blocks.join('\n');
  combined = combined
      .replaceAll(RegExp(r'<div[^>]+data-exclude-from-selection="true"[^>]*>[\s\S]*?</div>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</?(?:p|div|li|h[1-6])[^>]*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '');

  combined = _decodeHtmlEntities(combined)
      .replaceAll('\u00A0', ' ')
      .replaceAll('\u200B', ' ')
      .replaceAll(RegExp(r'\d*You might also like', caseSensitive: false), '')
      .replaceAll(RegExp(r'\d*Embed\s*$', caseSensitive: false, multiLine: true), '');

  return _plainToLines(combined)
      .where((l) => !RegExp(r'^(?:\d+\s+Contributors?|Lyrics)$', caseSensitive: false).hasMatch(l.text))
      .toList();
}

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

String _decodeHtmlEntities(String text) {
  if (!text.contains('&')) return text;
  return text
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
        final v = int.tryParse(m.group(1)!, radix: 16);
        return v != null ? String.fromCharCode(v) : m.group(0)!;
      })
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final v = int.tryParse(m.group(1)!);
        return v != null ? String.fromCharCode(v) : m.group(0)!;
      })
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}

bool _looksLikeKaraokeLrc(String raw) {
  final line = RegExp(r'^\[\d{1,8},\d{1,8}\].*\(\d{1,8},\d{1,8}');
  return raw.split('\n').any((l) => line.hasMatch(l.trim()));
}

/// Parses QQ/QRC and NetEase YRC millisecond word-timed karaoke format.
List<LyricLine> parseKaraokeLrcLyrics(String raw) {
  final lineRe = RegExp(r'^\[(\d{1,8}),(\d{1,8})\](.*)$');
  final prefixRe = RegExp(r'\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)([^()]*)');
  final suffixRe = RegExp(r'([^()]*)\((\d{1,8}),(\d{1,8})(?:,\d{1,8})?\)');
  final wordTimeRe = RegExp(r'\(\d{1,8},\d{1,8}(?:,\d{1,8})?\)');

  final lines = <LyricLine>[];
  for (final rawLine in _decodeHtmlEntities(raw).split('\n')) {
    final m = lineRe.firstMatch(rawLine.trim());
    if (m == null) continue;
    final lineStart = int.tryParse(m.group(1) ?? '0') ?? 0;
    final lineDur = int.tryParse(m.group(2) ?? '0') ?? 0;
    final body = m.group(3) ?? '';

    final prefixedWords = <LyricWord>[];
    for (final wm in prefixRe.allMatches(body)) {
      final ws = int.tryParse(wm.group(1) ?? '0') ?? 0;
      final wd = int.tryParse(wm.group(2) ?? '0') ?? 0;
      final wt = wm.group(3) ?? '';
      if (wt.isNotEmpty) {
        prefixedWords.add(LyricWord(timeMs: ws, endMs: ws + wd, text: wt));
      }
    }

    final suffixedWords = <LyricWord>[];
    for (final wm in suffixRe.allMatches(body)) {
      final wt = wm.group(1) ?? '';
      final ws = int.tryParse(wm.group(2) ?? '0') ?? 0;
      final wd = int.tryParse(wm.group(3) ?? '0') ?? 0;
      if (wt.isNotEmpty) {
        suffixedWords.add(LyricWord(timeMs: ws, endMs: ws + wd, text: wt));
      }
    }

    final words = prefixedWords.fold<int>(0, (s, w) => s + w.text.length) >=
            suffixedWords.fold<int>(0, (s, w) => s + w.text.length)
        ? prefixedWords
        : suffixedWords;
    if (words.isEmpty) continue;
    final text = body.replaceAll(wordTimeRe, '').trim();
    if (text.isEmpty) continue;
    lines.add(LyricLine(
      timeMs: lineStart < words.first.timeMs ? lineStart : words.first.timeMs,
      text: text,
      sungUntilMs: lineDur > 0 ? lineStart + lineDur : null,
      words: words,
    ));
  }
  lines.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  return lines;
}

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
