import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/addon_client.dart';
import 'package:rexon_home/src/features/music/services/jiosaavn_service.dart';
import 'package:rexon_home/src/features/music/services/yt_music_auth_service.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

class _PlaybackClientSpec {
  final String name;
  final String clientId;
  final String version;
  final String userAgent;
  final Map<String, dynamic> extraClientFields;

  const _PlaybackClientSpec({
    required this.name,
    required this.clientId,
    required this.version,
    required this.userAgent,
    this.extraClientFields = const {},
  });

  /// Matches BitChord's PlayerClient.mediaHeaders(): native app clients must NOT
  /// send browser Origin/Referer headers to googlevideo.com.
  Map<String, String> mediaHeaders() => {
        'User-Agent': userAgent,
      };
}

const List<_PlaybackClientSpec> _kPlaybackClients = [
  _PlaybackClientSpec(
    name: 'VISIONOS',
    clientId: '16',
    version: '0.1',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15',
  ),
  _PlaybackClientSpec(
    name: 'ANDROID_VR',
    clientId: '28',
    version: '1.65.10',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    extraClientFields: {
      'deviceMake': 'Oculus',
      'deviceModel': 'Quest 3',
      'osName': 'Android',
      'osVersion': '12L',
      'androidSdkVersion': 32,
    },
  ),
  _PlaybackClientSpec(
    name: 'ANDROID',
    clientId: '3',
    version: '20.10.38',
    userAgent: 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
    extraClientFields: {
      'osName': 'Android',
      'osVersion': '11',
      'androidSdkVersion': 30,
    },
  ),
  _PlaybackClientSpec(
    name: 'IOS',
    clientId: '5',
    version: '21.26.4',
    userAgent:
        'com.google.ios.youtube/21.26.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
    extraClientFields: {
      'deviceMake': 'Apple',
      'deviceModel': 'iPhone16,2',
      'osName': 'iPhone',
      'osVersion': '18.3.2.22D82',
    },
  ),
  _PlaybackClientSpec(
    name: 'ANDROID_MUSIC',
    clientId: '21',
    version: '8.39.42',
    userAgent:
        'com.google.android.apps.youtube.music/8.39.42 (Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002) gzip',
    extraClientFields: {
      'osName': 'Android',
      'osVersion': '15',
      'androidSdkVersion': 35,
    },
  ),
];

/// Local loopback streaming proxy for ExoPlayer (`just_audio`):
/// 1. Uses the exact same Dart HTTP stack that minted the `/player` URL
///    (eliminating Dart vs Java HttpURLConnection IP mismatches).
/// 2. Splits reads into bounded 512 KB HTTP Range requests just like BitChord's
///    ChunkedDataSource so googlevideo serves bytes at full speed without 403/throttling.
class MusicStreamProxy {
  HttpServer? _server;
  Future<HttpServer>? _serverFuture;
  final Map<String, StreamResolutionInfo> _routes = {};
  final Map<String, int> _lengths = {};
  late final HttpClient _http;

  MusicStreamProxy()
      : _http = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12)
          ..idleTimeout = const Duration(seconds: 30);

  Future<String> registerStream(
    StreamResolutionInfo info, {
    int? contentLength,
  }) async {
    _serverFuture ??= HttpServer.bind(InternetAddress.loopbackIPv4, 0)
      ..then((s) {
        _server = s;
        s.listen(_handleRequest);
      });
    final server = _server ?? await _serverFuture!;

    final clen = contentLength ??
        info.contentLength ??
        int.tryParse(Uri.tryParse(info.url)?.queryParameters['clen'] ?? '');
    final token =
        '${info.videoId}_${DateTime.now().millisecondsSinceEpoch}_${_routes.length}';
    _routes[token] = info;
    if (clen != null && clen > 0) {
      _lengths[token] = clen;
    }
    if (_routes.length > 32) {
      final oldest = _routes.keys.first;
      _routes.remove(oldest);
      _lengths.remove(oldest);
    }
    final ext = _extForMime(info.mimeType);
    return 'http://127.0.0.1:${server.port}/s/$token.$ext';
  }

  static String _extForMime(String mimeType) {
    final m = mimeType.toLowerCase();
    if (m.contains('flac')) return 'flac';
    if (m.contains('wav')) return 'wav';
    if (m.contains('webm') || m.contains('opus')) return 'webm';
    if (m.contains('mpeg') || m.contains('mp3')) return 'mp3';
    return 'm4a';
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final segs = req.uri.pathSegments;
      if (segs.length < 2 || segs.first != 's') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final fileSeg = segs[1];
      final dot = fileSeg.lastIndexOf('.');
      final token = dot > 0 ? fileSeg.substring(0, dot) : fileSeg;
      final info = _routes[token];
      if (info == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      var total = _lengths[token];
      if (total == null) {
        total = await _probeContentLength(info);
        if (total != null && total > 0) {
          _lengths[token] = total;
        }
      }

      final mime = info.mimeType.split(';').first.trim();
      req.response.persistentConnection = false;
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (mime.isNotEmpty) {
        req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
      }

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int? requestedEnd;
      var isRange = false;

      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        isRange = true;
        final spec = rangeHeader.substring(6).split(',').first.trim();
        final dash = spec.indexOf('-');
        if (dash >= 0) {
          final startStr = spec.substring(0, dash).trim();
          final endStr = spec.substring(dash + 1).trim();
          if (startStr.isNotEmpty) {
            start = int.tryParse(startStr) ?? 0;
          }
          if (endStr.isNotEmpty) {
            requestedEnd = int.tryParse(endStr);
          }
        }
      }

      if (total != null && total > 0) {
        start = max(0, start);
        if (start >= total) {
          req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes */$total',
          );
          await req.response.close();
          return;
        }
        final end = (requestedEnd != null && requestedEnd < total)
            ? max(start, requestedEnd)
            : total - 1;
        final length = max(0, end - start + 1);
        req.response.statusCode =
            isRange ? HttpStatus.partialContent : HttpStatus.ok;
        req.response.contentLength = length;
        if (isRange) {
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$total',
          );
        }
        if (req.method == 'HEAD') {
          await req.response.close();
          return;
        }
        await req.response.flush();
        await _pipeChunked(info, req.response, start, end);
      } else {
        // Fallback when upstream clen is unknown: proxy single range/stream directly.
        final upReq = await _http.openUrl(req.method, Uri.parse(info.url));
        upReq.persistentConnection = false;
        info.headers.forEach(upReq.headers.set);
        if (rangeHeader != null) {
          upReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
        }
        final upResp = await upReq.close();
        req.response.statusCode = upResp.statusCode;
        final cr = upResp.headers.value(HttpHeaders.contentRangeHeader);
        if (cr != null) {
          req.response.headers.set(HttpHeaders.contentRangeHeader, cr);
        }
        if (upResp.contentLength > 0) {
          req.response.contentLength = upResp.contentLength;
        }
        if (req.method != 'HEAD') {
          await upResp.pipe(req.response);
        } else {
          await upResp.drain<void>();
          await req.response.close();
        }
      }
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<int?> _probeContentLength(StreamResolutionInfo info) async {
    try {
      final r = await _http.getUrl(Uri.parse(info.url));
      info.headers.forEach(r.headers.set);
      r.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      final resp = await r.close();
      final cr = resp.headers.value(HttpHeaders.contentRangeHeader);
      await resp.drain<void>();
      if (cr != null) {
        final slash = cr.lastIndexOf('/');
        if (slash >= 0) {
          return int.tryParse(cr.substring(slash + 1).trim());
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _pipeChunked(
    StreamResolutionInfo info,
    HttpResponse out,
    int start,
    int end,
  ) async {
    const chunkSize = 512 * 1024; // 512 KB bounded chunks per BitChord PlayerClient.kt
    var cursor = start;
    var downstreamClosed = false;
    unawaited(
      out.done.then((_) {
        downstreamClosed = true;
      }).catchError((_) {
        downstreamClosed = true;
      }),
    );
    out.bufferOutput = false;
    try {
      while (cursor <= end && !downstreamClosed) {
        final chunkEnd = min(end, cursor + chunkSize - 1);
        var chunkSucceeded = false;
        for (var attempt = 0; attempt < 4 && !downstreamClosed; attempt++) {
          final attemptStart = cursor;
          HttpClientRequest? upReq;
          try {
            upReq = await _http.getUrl(Uri.parse(info.url));
            if (downstreamClosed) {
              upReq.abort();
              return;
            }
            // Use fresh socket on retry so half-open pooled connections never loop failures.
            upReq.persistentConnection = attempt == 0;
            info.headers.forEach(upReq.headers.set);
            upReq.headers
                .set(HttpHeaders.rangeHeader, 'bytes=$attemptStart-$chunkEnd');
            final upResp = await upReq.close();
            if (upResp.statusCode < 200 || upResp.statusCode >= 300) {
              await upResp.drain<void>();
              if (attempt == 3 || downstreamClosed) {
                return;
              }
              await Future<void>.delayed(Duration(milliseconds: 160 * (attempt + 1)));
              continue;
            }
            await for (final bytes in upResp) {
              if (downstreamClosed) {
                upReq.abort();
                return;
              }
              out.add(bytes);
              cursor += bytes.length;
            }
            await out.flush();
            if (cursor > attemptStart) {
              chunkSucceeded = true;
              break;
            }
          } catch (e) {
            upReq?.abort();
            // If downstream ExoPlayer closed the local socket (seek/skip), stop immediately.
            if (downstreamClosed ||
                (e is SocketException &&
                    (e.osError?.errorCode == 32 || e.osError?.errorCode == 104))) {
              return;
            }
            if (attempt == 3) rethrow;
            await Future<void>.delayed(Duration(milliseconds: 160 * (attempt + 1)));
          }
        }
        if (!chunkSucceeded) break;
      }
    } catch (_) {} finally {
      try {
        await out.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    _routes.clear();
    _lengths.clear();
    await _server?.close(force: true);
    _server = null;
    _http.close(force: true);
  }
}

class MusicStreamResolver {
  MusicStreamResolver({Dio? dio})
      : _proxy = MusicStreamProxy(),
        _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              receiveTimeout: const Duration(seconds: 15),
            ));

  final MusicStreamProxy _proxy;
  final Dio _dio;
  final yt.YoutubeExplode _explode = yt.YoutubeExplode();
  final Map<String, StreamResolutionInfo> _cache = {};
  String? _visitorData;
  int _visitorFetchedAtMs = 0;

  void clearCache() => _cache.clear();

  void invalidateTrack(String videoId) => _cache.remove(videoId);

  Future<String> toPlayableProxyUrl(StreamResolutionInfo info) async {
    if (info.isOffline) return info.url;
    return _proxy.registerStream(info);
  }

  Future<String?> _ensureVisitorData([String? hintVisitorData]) async {
    if (hintVisitorData != null && hintVisitorData.isNotEmpty) {
      _visitorData = hintVisitorData;
      _visitorFetchedAtMs = DateTime.now().millisecondsSinceEpoch;
      return _visitorData;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_visitorData != null && now - _visitorFetchedAtMs < 6 * 3600 * 1000) {
      return _visitorData;
    }
    try {
      final resp = await _dio.get<String>(
        'https://music.youtube.com/sw.js_data',
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
          },
        ),
      );
      final match = RegExp(r'Cg[A-Za-z0-9_%-]{20,}').firstMatch(resp.data ?? '');
      if (match != null) {
        _visitorData = match.group(0);
        _visitorFetchedAtMs = now;
      }
    } catch (_) {}
    return _visitorData;
  }

  static Future<Directory> downloadsDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/rexon_music_downloads');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  final JioSaavnService _jiosaavn = JioSaavnService();
  final AddonClient _addonClient = AddonClient();

  static Future<File?> findDownloadedFile(String videoId) async {
    if (videoId.isEmpty) return null;
    try {
      final dir = await downloadsDir();
      for (final ext in const ['flac', 'wav', 'm4a', 'webm', 'opus', 'mp3', 'ogg']) {
        final f = File('${dir.path}/$videoId.$ext');
        if (await f.exists() && await f.length() > 1024) return f;
      }
    } catch (_) {}
    return null;
  }

  Future<StreamResolutionInfo> resolve(
    MusicTrack track, {
    MusicAudioQuality quality = MusicAudioQuality.lossless,
    int? maxKbps,
    bool jiosaavnEnabled = true,
    List<MusicAddonConfig> addons = const [],
    String? cookie,
    String? authUser,
    String? visitorData,
    Set<String> excludeClients = const {},
    bool preferOpus = false,
  }) async {
    final effectiveMaxKbps = maxKbps ?? quality.maxKbps;

    if (track.localPath != null && await File(track.localPath!).exists()) {
      final lower = track.localPath!.toLowerCase();
      final isLosslessFile = lower.endsWith('.flac') ||
          lower.endsWith('.wav') ||
          lower.endsWith('.alac') ||
          lower.endsWith('.aiff');
      return StreamResolutionInfo(
        videoId: track.id,
        url: Uri.file(track.localPath!).toString(),
        mimeType: lower.endsWith('.flac')
            ? 'audio/flac'
            : (lower.endsWith('.wav') ? 'audio/wav' : 'audio/local'),
        kbps: isLosslessFile ? 1411 : 320,
        clientName: 'Local Storage',
        sourceKind: MusicStreamSourceKind.local,
        sourceLabel: 'Device',
        isLossless: isLosslessFile,
        sampleRateHz: isLosslessFile ? 44100 : null,
        bitDepth: isLosslessFile ? 16 : null,
        isOffline: true,
        resolvedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    final downloaded = await findDownloadedFile(track.id);
    if (downloaded != null) {
      final lower = downloaded.path.toLowerCase();
      final isLosslessFile = lower.endsWith('.flac') || lower.endsWith('.wav');
      return StreamResolutionInfo(
        videoId: track.id,
        url: Uri.file(downloaded.path).toString(),
        mimeType: lower.endsWith('.flac')
            ? 'audio/flac'
            : (lower.endsWith('.wav')
                ? 'audio/wav'
                : (lower.endsWith('.webm') ? 'audio/webm' : 'audio/mp4')),
        kbps: isLosslessFile ? 1411 : 256,
        clientName: 'Offline Cache',
        sourceKind: MusicStreamSourceKind.local,
        sourceLabel: 'Downloaded',
        isLossless: isLosslessFile,
        sampleRateHz: isLosslessFile ? 44100 : null,
        bitDepth: isLosslessFile ? 16 : null,
        isOffline: true,
        resolvedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cached = _cache[track.id];
    if (cached != null &&
        !excludeClients.contains(cached.clientName) &&
        (!preferOpus || cached.mimeType.contains('webm')) &&
        (quality == MusicAudioQuality.lossless || !cached.isLossless) &&
        cached.kbps <= effectiveMaxKbps + 24 &&
        nowMs - cached.resolvedAtMs < 40 * 60 * 1000) {
      return cached;
    }

    // 0a. Enabled Lossless Addon Servers (only when active ceiling permits addons -> Lossless)
    if (quality.permitsAddons &&
        addons.isNotEmpty &&
        !track.isPodcast &&
        !excludeClients.contains('ADDON_ALL')) {
      for (final addon in addons) {
        if (!addon.enabled || addon.url.trim().isEmpty) continue;
        final clientTag = 'ADDON:${addon.id}';
        if (excludeClients.contains(clientTag)) continue;
        try {
          final res = await _addonClient
              .resolveBestForTrack(addon, track, quality: quality)
              .timeout(const Duration(seconds: 5));
          if (res != null && res.url.isNotEmpty) {
            final mime = switch (res.format) {
              'flac' => 'audio/flac',
              'wav' => 'audio/wav',
              'alac' => 'audio/mp4',
              'opus' => 'audio/webm',
              _ => 'audio/mpeg',
            };
            final info = StreamResolutionInfo(
              videoId: track.id,
              url: res.url,
              headers: res.headers,
              kbps: res.bitrateKbps ?? (res.isLossless ? 1411 : 320),
              mimeType: mime,
              clientName: clientTag,
              sourceKind: MusicStreamSourceKind.addon,
              sourceLabel: res.addonLabel,
              isLossless: res.isLossless,
              sampleRateHz: res.sampleRateHz ?? (res.isLossless ? 44100 : null),
              bitDepth: res.bitDepth ?? (res.isLossless ? 16 : null),
              resolvedAtMs: nowMs,
            );
            _cache[track.id] = info;
            return info;
          }
        } catch (_) {}
      }
    }

    // 0b. JioSaavn high-bitrate 320kbps AAC (permitted for High & Lossless, just like BitChord)
    if (jiosaavnEnabled &&
        quality.permitsJioSaavn &&
        !track.isPodcast &&
        !excludeClients.contains('JIOSAAVN') &&
        !preferOpus &&
        !track.id.startsWith('local_')) {
      try {
        final saavn = await _jiosaavn
            .resolveBestForTrack(
              track,
              maxKbps: effectiveMaxKbps.clamp(160, 320),
            )
            .timeout(const Duration(seconds: 4));
        if (saavn != null) {
          final info = StreamResolutionInfo(
            videoId: track.id,
            url: saavn.url,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
            },
            kbps: saavn.bitrateKbps,
            mimeType: 'audio/mp4',
            clientName: 'JIOSAAVN',
            sourceKind: MusicStreamSourceKind.jiosaavn,
            sourceLabel: 'JioSaavn',
            isLossless: false,
            resolvedAtMs: nowMs,
          );
          _cache[track.id] = info;
          return info;
        }
      } catch (_) {}
    }

    final vd = await _ensureVisitorData(visitorData);
    String? lastReason;

    // 1. Unauthenticated device clients with minted visitorData & matching stack
    for (final spec in _kPlaybackClients) {
      final tag = '${spec.name}:${spec.version}';
      if (excludeClients.contains(spec.name) || excludeClients.contains(tag)) {
        continue;
      }
      try {
        final attempt = await _tryInnertubeClient(
          track.id,
          spec,
          maxKbps: effectiveMaxKbps,
          visitorData: vd,
          preferOpus: preferOpus || quality == MusicAudioQuality.medium,
        );
        if (attempt.info != null) {
          _cache[track.id] = attempt.info!;
          return attempt.info!;
        }
        if (attempt.reason != null) lastReason = attempt.reason;
      } catch (_) {}
    }

    // 2. Signed-in fallback for restricted/age-gated tracks
    if (cookie != null && hasSapisidCookie(cookie)) {
      for (final spec in _kPlaybackClients) {
        try {
          final attempt = await _tryInnertubeClient(
            track.id,
            spec,
            maxKbps: effectiveMaxKbps,
            visitorData: vd,
            cookie: cookie,
            authUser: authUser ?? '0',
            preferOpus: preferOpus || quality == MusicAudioQuality.medium,
          );
          if (attempt.info != null) {
            _cache[track.id] = attempt.info!;
            return attempt.info!;
          }
          if (attempt.reason != null) lastReason = attempt.reason;
        } catch (_) {}
      }
    }

    // 3. Cipher-solving failsafe via youtube_explode_dart TV / AndroidVR clients
    if (!excludeClients.contains('YT_CIPHER_FALLBACK')) {
      try {
        final manifest = await _explode.videos.streamsClient.getManifest(
          track.id,
          ytClients: [yt.YoutubeApiClient.tv, yt.YoutubeApiClient.androidVr],
        );
        final audioOnly = manifest.audioOnly.toList();
        if (audioOnly.isNotEmpty) {
          audioOnly.sort((a, b) =>
              (a.bitrate.bitsPerSecond ~/ 1000).compareTo(b.bitrate.bitsPerSecond ~/ 1000));
          final eligible = audioOnly
              .where((s) => (s.bitrate.bitsPerSecond ~/ 1000) <= effectiveMaxKbps)
              .toList();
          final ordered = eligible.isNotEmpty
              ? eligible.reversed.toList()
              : audioOnly.reversed.toList();
          for (final chosen in ordered) {
            final url = chosen.url.toString();
            final clen = chosen.size.totalBytes;
            final headers = const {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
            };
            if (await _probeStreamUrl(url, headers, contentLength: clen)) {
              final kbps = (chosen.bitrate.bitsPerSecond ~/ 1000).clamp(48, 320);
              final info = StreamResolutionInfo(
                videoId: track.id,
                url: url,
                headers: headers,
                kbps: kbps,
                mimeType: chosen.codec.mimeType,
                clientName: 'YT_CIPHER_FALLBACK',
                contentLength: clen > 0 ? clen : null,
                resolvedAtMs: nowMs,
              );
              _cache[track.id] = info;
              return info;
            }
          }
        }
      } catch (e) {
        lastReason ??= e.toString();
      }
    }

    throw StateError(
      lastReason != null
          ? 'Stream unavailable: $lastReason'
          : 'No playable audio stream returned for ${track.title}',
    );
  }

  /// Background pre-warmer: resolves upcoming track URLs without disturbing playback.
  Future<void> prefetch(
    MusicTrack track, {
    MusicAudioQuality quality = MusicAudioQuality.lossless,
    bool jiosaavnEnabled = true,
    List<MusicAddonConfig> addons = const [],
    String? cookie,
    String? authUser,
    String? visitorData,
  }) async {
    if (track.isLocal || _cache.containsKey(track.id)) return;
    try {
      await resolve(
        track,
        quality: quality,
        jiosaavnEnabled: jiosaavnEnabled,
        addons: addons,
        cookie: cookie,
        authUser: authUser,
        visitorData: visitorData,
      );
    } catch (_) {}
  }

  Future<({StreamResolutionInfo? info, String? reason})> _tryInnertubeClient(
    String videoId,
    _PlaybackClientSpec spec, {
    required int maxKbps,
    String? visitorData,
    String? cookie,
    String authUser = '0',
    bool preferOpus = false,
  }) async {
    final headers = <String, dynamic>{
      'Content-Type': 'application/json',
      'User-Agent': spec.userAgent,
      'X-YouTube-Client-Name': spec.clientId,
      'X-YouTube-Client-Version': spec.version,
      if (visitorData != null && visitorData.isNotEmpty)
        'X-Goog-Visitor-Id': visitorData,
    };

    if (cookie != null) {
      headers['Cookie'] = cookie;
      headers['X-Goog-AuthUser'] = authUser;
      final sapisid = extractSapisidFromCookie(cookie);
      if (sapisid != null) {
        headers['Authorization'] = computeSapisidHash(
          sapisid,
          origin: 'https://www.youtube.com',
        );
      }
    }

    final resp = await _dio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/player',
      queryParameters: {'prettyPrint': 'false'},
      data: {
        'context': {
          'client': {
            'clientName': spec.name,
            'clientVersion': spec.version,
            'hl': 'en',
            'gl': 'IN',
            if (visitorData != null && visitorData.isNotEmpty)
              'visitorData': visitorData,
            ...spec.extraClientFields,
          },
        },
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
      options: Options(headers: headers, validateStatus: (_) => true),
    );

    final data = resp.data;
    if (data == null || resp.statusCode != 200) {
      return (info: null, reason: 'HTTP ${resp.statusCode} (${spec.name})');
    }
    final playability = data['playabilityStatus'] as Map<String, dynamic>?;
    final status = playability?['status']?.toString();
    if (status != 'OK') {
      return (
        info: null,
        reason: playability?['reason']?.toString() ?? '$status (${spec.name})',
      );
    }

    final loudnessDb =
        ((data['playerConfig'] as Map?)?['audioConfig'] as Map?)?['loudnessDb']
            as num?;

    final streamingData = data['streamingData'] as Map<String, dynamic>?;
    if (streamingData == null) {
      return (info: null, reason: 'No streamingData (${spec.name})');
    }

    final adaptive = (streamingData['adaptiveFormats'] as List?) ?? const [];
    final audioCandidates = <Map<String, dynamic>>[];
    for (final raw in adaptive) {
      if (raw is! Map<String, dynamic>) continue;
      final mime = (raw['mimeType'] as String?) ?? '';
      final url = raw['url'] as String?;
      if (url != null && url.isNotEmpty && mime.startsWith('audio/')) {
        audioCandidates.add(raw);
      }
    }
    if (audioCandidates.isEmpty) {
      return (info: null, reason: 'No direct audio URLs (${spec.name})');
    }

    int kbpsOf(Map<String, dynamic> fmt) =>
        (((fmt['averageBitrate'] ?? fmt['bitrate']) as num?)?.toInt() ?? 128000) ~/
        1000;

    // Prefer M4A/MP4 at >= 96 kbps unless preferOpus recovery is requested
    int rankFormat(Map<String, dynamic> fmt) {
      final kbps = kbpsOf(fmt);
      final mime = (fmt['mimeType'] as String?) ?? '';
      final isMp4 = mime.contains('mp4');
      final isWebm = mime.contains('webm');
      final bonus = preferOpus
          ? (isWebm && kbps >= 64 ? 1000 : 0)
          : (isMp4 && kbps >= 96 ? 1000 : 0);
      return bonus + kbps;
    }

    audioCandidates.sort((a, b) => kbpsOf(a).compareTo(kbpsOf(b)));
    final underCeiling =
        audioCandidates.where((f) => kbpsOf(f) <= maxKbps).toList();
    final pool = (underCeiling.isNotEmpty ? underCeiling : audioCandidates).toList()
      ..sort((a, b) => rankFormat(b).compareTo(rankFormat(a)));

    final mHeaders = spec.mediaHeaders();
    for (final candidate in pool) {
      final url = candidate['url'] as String;
      final clen = int.tryParse((candidate['contentLength'] ?? '').toString()) ??
          int.tryParse(Uri.tryParse(url)?.queryParameters['clen'] ?? '');
      if (await _probeStreamUrl(url, mHeaders, contentLength: clen)) {
        return (
          info: StreamResolutionInfo(
            videoId: videoId,
            url: url,
            headers: mHeaders,
            kbps: kbpsOf(candidate),
            mimeType: (candidate['mimeType'] as String?) ?? 'audio/mp4',
            clientName: spec.name,
            loudnessDb: loudnessDb?.toDouble(),
            contentLength: clen,
            resolvedAtMs: DateTime.now().millisecondsSinceEpoch,
          ),
          reason: null,
        );
      }
    }

    return (info: null, reason: 'Stream probe 403/failed (${spec.name})');
  }

  Future<bool> _probeStreamUrl(
    String url,
    Map<String, String> headers, {
    int? contentLength,
  }) async {
    try {
      final r = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          receiveTimeout: const Duration(seconds: 6),
          headers: {
            ...headers,
            'Range': 'bytes=0-1023',
          },
        ),
      );
      final code = r.statusCode ?? 0;
      if (code < 200 || code >= 300 || (r.data?.isEmpty ?? true)) {
        return false;
      }
      // Verify the URL isn't gated at 1 MB (1,048,576 bytes) like unauthenticated ANDROID/IOS!
      if (contentLength != null && contentLength > 1050000) {
        final r2 = await _dio.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            validateStatus: (_) => true,
            receiveTimeout: const Duration(seconds: 6),
            headers: {
              ...headers,
              'Range': 'bytes=1048576-1049599',
            },
          ),
        );
        final c2 = r2.statusCode ?? 0;
        if (c2 < 200 || c2 >= 300 || (r2.data?.isEmpty ?? true)) {
          return false;
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<File> downloadTrack(
    MusicTrack track, {
    void Function(double progress)? onProgress,
    String? cookie,
    String? authUser,
    String? visitorData,
  }) async {
    final existing = await findDownloadedFile(track.id);
    if (existing != null) {
      onProgress?.call(1.0);
      return existing;
    }
    Future<StreamResolutionInfo> resolveForDownload(
      MusicTrack track, {
      MusicAudioQuality quality = MusicAudioQuality.lossless,
      bool jiosaavnEnabled = true,
      List<MusicAddonConfig> addons = const [],
    }) =>
        resolve(
          track,
          quality: quality,
          jiosaavnEnabled: jiosaavnEnabled,
          addons: addons,
          cookie: cookie,
          authUser: authUser,
          visitorData: visitorData,
        );

    final info = await resolveForDownload(track);
    if (info.isOffline) {
      final path = Uri.parse(info.url).toFilePath();
      return File(path);
    }
    final ext = MusicStreamProxy._extForMime(info.mimeType);
    final dir = await downloadsDir();
    final tmp = File('${dir.path}/${track.id}.$ext.part');
    final dest = File('${dir.path}/${track.id}.$ext');
    final total = info.contentLength ??
        int.tryParse(Uri.tryParse(info.url)?.queryParameters['clen'] ?? '');

    if (total != null && total > 0) {
      // Download using 512 KB range chunks to bypass YouTube's single-request throttling.
      const chunkSize = 512 * 1024;
      final sink = tmp.openWrite();
      var cursor = 0;
      try {
        while (cursor < total) {
          final chunkEnd = min(total - 1, cursor + chunkSize - 1);
          var ok = false;
          for (var attempt = 0; attempt < 4; attempt++) {
            try {
              final r = await _dio.get<List<int>>(
                info.url,
                options: Options(
                  responseType: ResponseType.bytes,
                  receiveTimeout: const Duration(seconds: 25),
                  headers: {
                    ...info.headers,
                    'Range': 'bytes=$cursor-$chunkEnd',
                  },
                ),
              );
              final bytes = r.data;
              if (bytes != null && bytes.isNotEmpty) {
                sink.add(bytes);
                cursor += bytes.length;
                onProgress?.call((cursor / total).clamp(0.0, 1.0));
                ok = true;
                break;
              }
            } catch (_) {
              if (attempt == 3) rethrow;
              await Future<void>.delayed(Duration(milliseconds: 250 * (attempt + 1)));
            }
          }
          if (!ok) {
            throw StateError('Download stalled at $cursor/$total bytes');
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } else {
      await _dio.download(
        info.url,
        tmp.path,
        options: Options(
          headers: info.headers,
          receiveTimeout: const Duration(minutes: 4),
        ),
        onReceiveProgress: (received, tot) {
          if (tot > 0) {
            onProgress?.call((received / tot).clamp(0.0, 1.0));
          }
        },
      );
    }
    await tmp.rename(dest.path);
    onProgress?.call(1.0);
    return dest;
  }

  void dispose() {
    unawaited(_proxy.close());
    _explode.close();
  }
}
