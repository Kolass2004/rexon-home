import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/track_matcher.dart';

class AddonManifest {
  final String name;
  final String? version;
  final String? description;
  final bool lossless;
  final int maxBitDepth;
  final int maxSampleRateHz;

  const AddonManifest({
    required this.name,
    this.version,
    this.description,
    this.lossless = true,
    this.maxBitDepth = 24,
    this.maxSampleRateHz = 192000,
  });

  factory AddonManifest.fromJson(Map<String, dynamic> json, String fallbackUrl) {
    final capabilities = json['capabilities'] is List
        ? (json['capabilities'] as List).map((e) => e.toString().toLowerCase()).toSet()
        : <String>{};
    final formats = json['formats'] is List
        ? (json['formats'] as List).map((e) => e.toString().toLowerCase()).toSet()
        : <String>{};
    final explicitLossless = json['lossless'] as bool?;
    final hasLosslessCap = explicitLossless ??
        (capabilities.contains('lossless') ||
            capabilities.contains('hires') ||
            formats.contains('flac') ||
            formats.contains('alac') ||
            formats.contains('wav') ||
            true);
    return AddonManifest(
      name: (json['name'] ?? json['title'] ?? _hostOf(fallbackUrl)).toString().trim(),
      version: json['version']?.toString(),
      description: json['description']?.toString(),
      lossless: hasLosslessCap,
      maxBitDepth: (json['maxBitDepth'] as num?)?.toInt() ?? 24,
      maxSampleRateHz: (json['maxSampleRate'] as num?)?.toInt() ?? 192000,
    );
  }

  static String _hostOf(String url) =>
      Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? url;
}

class AddonStreamResult {
  final String url;
  final String addonLabel;
  final String format;
  final int? bitrateKbps;
  final int? sampleRateHz;
  final int? bitDepth;
  final bool isLossless;
  final Map<String, String> headers;

  const AddonStreamResult({
    required this.url,
    required this.addonLabel,
    required this.format,
    this.bitrateKbps,
    this.sampleRateHz,
    this.bitDepth,
    required this.isLossless,
    this.headers = const {},
  });
}

/// Client for BitChord's standard HTTP Music Addon protocol:
/// - `GET /manifest.json`
/// - `GET /search?q=...&title=...&artist=...&quality=lossless|high|...`
/// - `GET /stream/{id}?quality=...`
class AddonClient {
  final Dio _dio;

  AddonClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 10),
              headers: const {
                'Accept': 'application/json',
                'User-Agent': 'BitChord/1.0',
              },
            ));

  static String normalizeBaseUrl(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  Future<AddonManifest> fetchManifest(String baseUrl) async {
    final base = normalizeBaseUrl(baseUrl);
    if (base.isEmpty) throw ArgumentError('Empty addon URL');
    final resp = await _dio.get<dynamic>('$base/manifest.json');
    final data = resp.data is String
        ? jsonDecode(resp.data as String)
        : resp.data;
    if (data is! Map) {
      throw const FormatException('Invalid manifest JSON');
    }
    return AddonManifest.fromJson(Map<String, dynamic>.from(data), base);
  }

  Future<List<MusicTrack>> search(
    MusicAddonConfig addon,
    String query, {
    String? title,
    String? artist,
    MusicAudioQuality quality = MusicAudioQuality.lossless,
  }) async {
    final base = normalizeBaseUrl(addon.url);
    if (base.isEmpty || query.trim().isEmpty) return const [];
    final resp = await _dio.get<dynamic>(
      '$base/search',
      queryParameters: {
        'q': query.trim(),
        if (title != null && title.isNotEmpty) 'title': title,
        if (artist != null && artist.isNotEmpty) 'artist': artist,
        'quality': quality.name,
      },
    );
    final raw = resp.data is String
        ? jsonDecode(resp.data as String)
        : resp.data;
    final list = raw is List
        ? raw
        : (raw is Map ? (raw['results'] ?? raw['tracks'] ?? raw['items']) : null);
    if (list is! List) return const [];

    final out = <MusicTrack>[];
    for (final item in list) {
      if (item is! Map) continue;
      final t = parseAddonTrack(Map<String, dynamic>.from(item), addon);
      if (t != null) out.add(t);
    }
    return out;
  }

  Future<AddonStreamResult?> resolveBestForTrack(
    MusicAddonConfig addon,
    MusicTrack target, {
    MusicAudioQuality quality = MusicAudioQuality.lossless,
  }) async {
    final base = normalizeBaseUrl(addon.url);
    if (base.isEmpty || !addon.enabled) return null;

    final queries = TrackMatcher.buildQueries(target);
    if (queries.isEmpty) return null;

    final scored = <({int score, Map<String, dynamic> raw, MusicTrack track})>[];
    for (final q in queries) {
      try {
        final resp = await _dio.get<dynamic>(
          '$base/search',
          queryParameters: {
            'q': q,
            'title': TrackMatcher.searchableTitle(target.title, target.artistText),
            'artist': TrackMatcher.primaryArtist(target.artistText),
            'quality': quality.name,
          },
        );
        final raw = resp.data is String
            ? jsonDecode(resp.data as String)
            : resp.data;
        final list = raw is List
            ? raw
            : (raw is Map ? (raw['results'] ?? raw['tracks'] ?? raw['items']) : null);
        if (list is! List) continue;
        for (final entry in list) {
          if (entry is! Map) continue;
          final map = Map<String, dynamic>.from(entry);
          final parsed = parseAddonTrack(map, addon);
          if (parsed == null) continue;
          final s = TrackMatcher.score(target, parsed);
          if (s != null) {
            scored.add((score: s, raw: map, track: parsed));
          }
        }
        if (scored.isNotEmpty) break;
      } catch (_) {}
    }
    if (scored.isEmpty) return null;

    scored.sort((a, b) => b.score.compareTo(a.score));
    final best = scored.first;

    // 1) If the search item itself includes a stream URL, use it directly.
    final directUrl = (best.raw['streamUrl'] ?? best.raw['url'] ?? '').toString().trim();
    if (directUrl.startsWith('http://') || directUrl.startsWith('https://')) {
      return _buildStreamResult(directUrl, best.raw, addon);
    }

    // 2) Otherwise query `/stream/{id}` just like BitChord AddonClient.
    final rawId = (best.raw['id'] ?? '').toString().trim();
    if (rawId.isEmpty) return null;

    final streamResp = await _dio.get<dynamic>(
      '$base/stream/${Uri.encodeComponent(rawId)}',
      queryParameters: {'quality': quality.name},
      options: Options(validateStatus: (code) => code != null && code < 500),
    );
    if (streamResp.statusCode == null || streamResp.statusCode! >= 400) {
      return null;
    }

    final streamData = streamResp.data is String
        ? _tryJson(streamResp.data as String)
        : streamResp.data;
    if (streamData is Map) {
      final map = Map<String, dynamic>.from(streamData);
      final url = (map['url'] ?? map['streamUrl'] ?? map['href'] ?? '').toString().trim();
      if (url.isEmpty) return null;
      final resolved = url.startsWith('/') ? '$base$url' : url;
      return _buildStreamResult(resolved, map, addon);
    }

    // Addon returned a direct audio redirect URL or text URL
    final realUri = streamResp.realUri.toString();
    if (realUri.isNotEmpty && !realUri.endsWith('/stream/${Uri.encodeComponent(rawId)}')) {
      return _buildStreamResult(realUri, best.raw, addon);
    }
    return null;
  }

  static AddonStreamResult _buildStreamResult(
    String url,
    Map<String, dynamic> meta,
    MusicAddonConfig addon,
  ) {
    final fmt = (meta['format'] ??
            meta['codec'] ??
            meta['mimeType'] ??
            _inferFormatFromUrl(url))
        .toString()
        .toLowerCase();
    final sampleRate = (meta['sampleRate'] ?? meta['sample_rate']) as num?;
    final bitDepth = (meta['bitDepth'] ?? meta['bit_depth']) as num?;
    final bitrate = (meta['bitrate'] ?? meta['kbps']) as num?;
    final explicitLossless = meta['lossless'] as bool?;
    final isLossless = explicitLossless ??
        (fmt.contains('flac') ||
            fmt.contains('alac') ||
            fmt.contains('wav') ||
            fmt.contains('aiff') ||
            fmt.contains('pcm') ||
            fmt.contains('lossless'));
    final headers = <String, String>{};
    if (meta['headers'] is Map) {
      (meta['headers'] as Map).forEach((k, v) {
        if (k != null && v != null) headers[k.toString()] = v.toString();
      });
    }
    return AddonStreamResult(
      url: url,
      addonLabel: addon.displayLabel,
      format: fmt.isEmpty ? (isLossless ? 'flac' : 'aac') : fmt,
      bitrateKbps: bitrate?.toInt(),
      sampleRateHz: sampleRate?.toInt(),
      bitDepth: bitDepth?.toInt(),
      isLossless: isLossless,
      headers: headers,
    );
  }

  static MusicTrack? parseAddonTrack(
    Map<String, dynamic> raw,
    MusicAddonConfig addon,
  ) {
    final id = (raw['id'] ?? raw['trackId'] ?? '').toString().trim();
    final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) return null;
    final artistsRaw = raw['artists'];
    final artists = <String>[];
    if (artistsRaw is List) {
      for (final a in artistsRaw) {
        if (a is Map && a['name'] != null) {
          artists.add(a['name'].toString());
        } else if (a != null) {
          artists.add(a.toString());
        }
      }
    } else if (raw['artist'] != null) {
      artists.add(raw['artist'].toString());
    }
    final durVal = (raw['durationSec'] ?? raw['duration'] ?? raw['durationMs']) as num?;
    int durationSec = 0;
    if (durVal != null && durVal > 0) {
      durationSec = durVal > 10000 ? (durVal ~/ 1000) : durVal.toInt();
    }
    return MusicTrack(
      id: 'addon_${addon.id}_$id',
      title: title,
      artists: artists.isEmpty
          ? const [MusicArtistRef(name: 'Unknown Artist')]
          : artists.map((name) => MusicArtistRef(name: name)).toList(),
      album: raw['album']?.toString(),
      durationSeconds: durationSec,
      thumbnailUrl: (raw['artwork'] ?? raw['thumbnail'] ?? raw['cover'])?.toString(),
    );
  }

  static String _inferFormatFromUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('.flac')) return 'flac';
    if (lower.contains('.m4a') || lower.contains('alac')) return 'alac';
    if (lower.contains('.wav')) return 'wav';
    if (lower.contains('.opus')) return 'opus';
    return '';
  }

  static dynamic _tryJson(String raw) {
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }
}
