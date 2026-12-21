import 'dart:convert';

enum QueueTier { userQueue, context, autoplay }

enum MusicRepeatMode { off, all, one }

enum MusicLikeStatus { indifferent, like, dislike }

enum MusicShelfItemType { song, video, album, playlist, artist, podcast, mood }

class MusicArtistRef {
  final String name;
  final String? browseId;

  const MusicArtistRef({required this.name, this.browseId});

  factory MusicArtistRef.fromJson(Map<String, dynamic> json) => MusicArtistRef(
        name: (json['name'] as String?) ?? '',
        browseId: json['browseId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        if (browseId != null) 'browseId': browseId,
      };
}

class MusicTrack {
  final String id;
  final String title;
  final List<MusicArtistRef> artists;
  final String? album;
  final String? albumId;
  final int durationSeconds;
  final String? thumbnailUrl;
  final String? localPath;
  final bool isVideo;
  final bool isPodcast;
  final bool isExplicit;
  final String? setVideoId;
  final String? feedbackToken;
  final MusicLikeStatus likeStatus;
  final QueueTier queueTier;

  const MusicTrack({
    required this.id,
    required this.title,
    this.artists = const [],
    this.album,
    this.albumId,
    this.durationSeconds = 0,
    this.thumbnailUrl,
    this.localPath,
    this.isVideo = false,
    this.isPodcast = false,
    this.isExplicit = false,
    this.setVideoId,
    this.feedbackToken,
    this.likeStatus = MusicLikeStatus.indifferent,
    this.queueTier = QueueTier.context,
  });

  bool get isLocal => localPath != null && localPath!.isNotEmpty && id.startsWith('local_');

  String get artistText => artists.isEmpty
      ? 'Unknown Artist'
      : artists.map((a) => a.name).where((n) => n.isNotEmpty).join(', ');

  String? get highResThumbnailUrl => artworkAt(thumbnailUrl, px: 1200);

  String get formattedDuration {
    if (durationSeconds <= 0) return '--:--';
    final mins = durationSeconds ~/ 60;
    final secs = durationSeconds % 60;
    if (mins >= 60) {
      final hrs = mins ~/ 60;
      final remMins = mins % 60;
      return '$hrs:${remMins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  MusicTrack copyWith({
    String? id,
    String? title,
    List<MusicArtistRef>? artists,
    String? album,
    String? albumId,
    int? durationSeconds,
    String? thumbnailUrl,
    String? localPath,
    bool? isVideo,
    bool? isPodcast,
    bool? isExplicit,
    String? setVideoId,
    String? feedbackToken,
    MusicLikeStatus? likeStatus,
    QueueTier? queueTier,
  }) {
    return MusicTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artists: artists ?? this.artists,
      album: album ?? this.album,
      albumId: albumId ?? this.albumId,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      localPath: localPath ?? this.localPath,
      isVideo: isVideo ?? this.isVideo,
      isPodcast: isPodcast ?? this.isPodcast,
      isExplicit: isExplicit ?? this.isExplicit,
      setVideoId: setVideoId ?? this.setVideoId,
      feedbackToken: feedbackToken ?? this.feedbackToken,
      likeStatus: likeStatus ?? this.likeStatus,
      queueTier: queueTier ?? this.queueTier,
    );
  }

  factory MusicTrack.fromJson(Map<String, dynamic> json) {
    final rawArtists = (json['artists'] as List?) ?? const [];
    final likeStr = json['likeStatus'] as String?;
    final tierStr = json['queueTier'] as String?;
    return MusicTrack(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Untitled',
      artists: rawArtists
          .whereType<Map<String, dynamic>>()
          .map(MusicArtistRef.fromJson)
          .toList(),
      album: json['album'] as String?,
      albumId: json['albumId'] as String?,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      thumbnailUrl: json['thumbnailUrl'] as String?,
      localPath: json['localPath'] as String?,
      isVideo: (json['isVideo'] as bool?) ?? false,
      isPodcast: (json['isPodcast'] as bool?) ?? false,
      isExplicit: (json['isExplicit'] as bool?) ?? false,
      setVideoId: json['setVideoId'] as String?,
      feedbackToken: json['feedbackToken'] as String?,
      likeStatus: MusicLikeStatus.values.firstWhere(
        (e) => e.name == likeStr,
        orElse: () => MusicLikeStatus.indifferent,
      ),
      queueTier: QueueTier.values.firstWhere(
        (e) => e.name == tierStr,
        orElse: () => QueueTier.context,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artists': artists.map((a) => a.toJson()).toList(),
        if (album != null) 'album': album,
        if (albumId != null) 'albumId': albumId,
        'durationSeconds': durationSeconds,
        if (thumbnailUrl != null) 'thumbnailUrl': thumbnailUrl,
        if (localPath != null) 'localPath': localPath,
        'isVideo': isVideo,
        'isPodcast': isPodcast,
        'isExplicit': isExplicit,
        if (setVideoId != null) 'setVideoId': setVideoId,
        if (feedbackToken != null) 'feedbackToken': feedbackToken,
        'likeStatus': likeStatus.name,
        'queueTier': queueTier.name,
      };
}

final RegExp _googleSizeHint = RegExp(r'w\d+-h\d+');
final RegExp _googleParamSizeHint = RegExp(r'=s\d+');
final RegExp _ytThumbNameRegex =
    RegExp(r'/(default|mqdefault|hqdefault|sddefault|hq720|maxresdefault)\.([a-zA-Z0-9]+)');
const Set<String> _ytUpgradedRenditions = {'sddefault', 'hq720', 'maxresdefault'};

bool _isGoogleImageHost(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'ggpht.com' ||
      host.endsWith('.ggpht.com') ||
      host == 'googleusercontent.com' ||
      host.endsWith('.googleusercontent.com');
}

bool _isYouTubeThumbnailHost(String url) {
  final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
  return host == 'i.ytimg.com' ||
      host.endsWith('.ytimg.com') ||
      host == 'img.youtube.com' ||
      host.endsWith('.youtube.com');
}

String _withYtRendition(String url, Match match, String rendition) {
  final replaced =
      '${url.substring(0, match.start)}/$rendition.${match.group(2)}${url.substring(match.end)}';
  final q = replaced.indexOf('?');
  return q >= 0 ? replaced.substring(0, q) : replaced;
}

/// BitChord-equivalent artwork resolution upscaling:
/// - Upgrades googleusercontent/ggpht size parameters (`=w1200-h1200` / `=s1200`)
/// - Upgrades YouTube video stills to `maxresdefault` or `sddefault` (stripping `sqp`/`rs`)
String? artworkAt(String? url, {int px = 1200}) {
  if (url == null || url.isEmpty) return url;
  final sized = url.replaceAll(_googleSizeHint, 'w$px-h$px');
  if (_isGoogleImageHost(url)) {
    return sized.replaceAll(_googleParamSizeHint, '=s$px');
  }
  if (_isYouTubeThumbnailHost(url)) {
    final match = _ytThumbNameRegex.firstMatch(sized);
    if (match == null) return sized;
    final current = match.group(1)!;
    final target = px >= 480
        ? 'maxresdefault'
        : (px >= 240
            ? 'sddefault'
            : (_ytUpgradedRenditions.contains(current) ? 'hqdefault' : current));
    return target == current ? sized : _withYtRendition(sized, match, target);
  }
  return sized;
}

/// Fallback `hqdefault` copy for older YouTube uploads without `maxresdefault`/`sddefault`.
String? youTubeThumbnailFallback(String? url) {
  if (url == null || !_isYouTubeThumbnailHost(url)) return null;
  final match = _ytThumbNameRegex.firstMatch(url);
  if (match == null || !_ytUpgradedRenditions.contains(match.group(1))) {
    return null;
  }
  return _withYtRendition(url, match, 'hqdefault');
}

String? upscaleYtThumbnail(String? url, {int size = 1200}) =>
    artworkAt(url, px: size);

class MusicShelfItem {
  final String id;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final MusicShelfItemType type;
  final String? browseId;
  final String? params;
  final String? playlistId;
  final bool isExplicit;
  final MusicTrack? track;

  const MusicShelfItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.thumbnailUrl,
    required this.type,
    this.browseId,
    this.params,
    this.playlistId,
    this.isExplicit = false,
    this.track,
  });

  String? get highResThumbnailUrl => artworkAt(thumbnailUrl, px: 544);
}

class MusicShelf {
  final String title;
  final String? strapline;
  final String? browseId;
  final String? params;
  final List<MusicShelfItem> items;
  final bool isQuickPicks;

  const MusicShelf({
    required this.title,
    this.strapline,
    this.browseId,
    this.params,
    this.items = const [],
    this.isQuickPicks = false,
  });
}

class MusicChip {
  final String title;
  final String? params;
  final bool selected;

  const MusicChip({
    required this.title,
    this.params,
    this.selected = false,
  });
}

class MusicHomeFeed {
  final List<MusicChip> chips;
  final List<MusicShelf> shelves;
  final String? continuation;

  const MusicHomeFeed({
    this.chips = const [],
    this.shelves = const [],
    this.continuation,
  });
}

class MoodGenreTile {
  final String title;
  final String browseId;
  final String? params;
  final int stripeColor;

  const MoodGenreTile({
    required this.title,
    required this.browseId,
    this.params,
    this.stripeColor = 0xFF3E8BFF,
  });
}

class MoodGenreSection {
  final String title;
  final List<MoodGenreTile> items;

  const MoodGenreSection({required this.title, this.items = const []});
}

class MusicExploreFeed {
  final List<MusicShelf> shelves;
  final List<MoodGenreTile> moodsAndGenres;

  const MusicExploreFeed({
    this.shelves = const [],
    this.moodsAndGenres = const [],
  });
}

enum MusicBrowseType { album, playlist, artist, mood }

class MusicBrowseDetail {
  final String browseId;
  final String? playlistId;
  final String? radioPlaylistId;
  final String? radioParams;
  final String title;
  final String subtitle;
  final String description;
  final String? thumbnailUrl;
  final MusicBrowseType type;
  final List<MusicTrack> tracks;
  final List<MusicShelf> shelves;
  final bool isSaved;
  final bool isSubscribed;
  final bool isOwned;
  final String? channelId;
  final String? continuation;

  const MusicBrowseDetail({
    required this.browseId,
    this.playlistId,
    this.radioPlaylistId,
    this.radioParams,
    required this.title,
    this.subtitle = '',
    this.description = '',
    this.thumbnailUrl,
    required this.type,
    this.tracks = const [],
    this.shelves = const [],
    this.isSaved = false,
    this.isSubscribed = false,
    this.isOwned = false,
    this.channelId,
    this.continuation,
  });

  MusicBrowseDetail copyWith({
    String? title,
    String? subtitle,
    List<MusicTrack>? tracks,
    List<MusicShelf>? shelves,
    bool? isSaved,
    bool? isSubscribed,
    String? continuation,
    bool clearContinuation = false,
  }) {
    return MusicBrowseDetail(
      browseId: browseId,
      playlistId: playlistId,
      radioPlaylistId: radioPlaylistId,
      radioParams: radioParams,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      description: description,
      thumbnailUrl: thumbnailUrl,
      type: type,
      tracks: tracks ?? this.tracks,
      shelves: shelves ?? this.shelves,
      isSaved: isSaved ?? this.isSaved,
      isSubscribed: isSubscribed ?? this.isSubscribed,
      isOwned: isOwned,
      channelId: channelId,
      continuation:
          clearContinuation ? null : (continuation ?? this.continuation),
    );
  }
}

class YouTubeProfile {
  final String name;
  final String? handle;
  final String? avatarUrl;
  final String? pageId;
  final String? dataSyncId;
  final String? authUser;
  final bool isBrandAccount;
  final bool isSelected;

  const YouTubeProfile({
    required this.name,
    this.handle,
    this.avatarUrl,
    this.pageId,
    this.dataSyncId,
    this.authUser,
    this.isBrandAccount = false,
    this.isSelected = false,
  });

  String get id => pageId ?? dataSyncId ?? authUser ?? name;

  factory YouTubeProfile.fromJson(Map<String, dynamic> json) => YouTubeProfile(
        name: (json['name'] as String?) ?? 'YouTube Channel',
        handle: json['handle'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        pageId: json['pageId'] as String?,
        dataSyncId: json['dataSyncId'] as String?,
        authUser: json['authUser'] as String?,
        isBrandAccount: (json['isBrandAccount'] as bool?) ?? false,
        isSelected: (json['isSelected'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        if (handle != null) 'handle': handle,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (pageId != null) 'pageId': pageId,
        if (dataSyncId != null) 'dataSyncId': dataSyncId,
        if (authUser != null) 'authUser': authUser,
        'isBrandAccount': isBrandAccount,
        'isSelected': isSelected,
      };
}

class MusicAccountSession {
  final String id;
  final String cookie;
  final String name;
  final String? email;
  final String? avatarUrl;
  final String? pageId;
  final String? dataSyncId;
  final String? authUser;
  final String? visitorData;
  final String? clientVersion;
  final List<YouTubeProfile> channels;

  const MusicAccountSession({
    required this.id,
    required this.cookie,
    this.name = 'YouTube Music',
    this.email,
    this.avatarUrl,
    this.pageId,
    this.dataSyncId,
    this.authUser,
    this.visitorData,
    this.clientVersion,
    this.channels = const [],
  });

  MusicAccountSession copyWith({
    String? cookie,
    String? name,
    String? email,
    String? avatarUrl,
    String? pageId,
    String? dataSyncId,
    String? authUser,
    String? visitorData,
    String? clientVersion,
    List<YouTubeProfile>? channels,
  }) {
    return MusicAccountSession(
      id: id,
      cookie: cookie ?? this.cookie,
      name: name ?? this.name,
      email: email ?? this.email,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      pageId: pageId ?? this.pageId,
      dataSyncId: dataSyncId ?? this.dataSyncId,
      authUser: authUser ?? this.authUser,
      visitorData: visitorData ?? this.visitorData,
      clientVersion: clientVersion ?? this.clientVersion,
      channels: channels ?? this.channels,
    );
  }

  factory MusicAccountSession.fromJson(Map<String, dynamic> json) =>
      MusicAccountSession(
        id: (json['id'] as String?) ?? 'default',
        cookie: (json['cookie'] as String?) ?? '',
        name: (json['name'] as String?) ?? 'YouTube Music',
        email: json['email'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        pageId: json['pageId'] as String?,
        dataSyncId: json['dataSyncId'] as String?,
        authUser: json['authUser'] as String?,
        visitorData: json['visitorData'] as String?,
        clientVersion: json['clientVersion'] as String?,
        channels: ((json['channels'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(YouTubeProfile.fromJson)
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'cookie': cookie,
        'name': name,
        if (email != null) 'email': email,
        if (avatarUrl != null) 'avatarUrl': avatarUrl,
        if (pageId != null) 'pageId': pageId,
        if (dataSyncId != null) 'dataSyncId': dataSyncId,
        if (authUser != null) 'authUser': authUser,
        if (visitorData != null) 'visitorData': visitorData,
        if (clientVersion != null) 'clientVersion': clientVersion,
        'channels': channels.map((c) => c.toJson()).toList(),
      };
}

class LyricWord {
  final int timeMs;
  final int endMs;
  final String text;

  const LyricWord({
    required this.timeMs,
    required this.endMs,
    required this.text,
  });
}

class LyricLine {
  final int timeMs;
  final String text;
  final int? sungUntilMs;
  final List<LyricWord> words;
  final bool isInstrumental;

  const LyricLine({
    required this.timeMs,
    required this.text,
    this.sungUntilMs,
    this.words = const [],
    this.isInstrumental = false,
  });
}

class LyricsResult {
  final String source;
  final List<LyricLine> lines;
  final bool isSynced;

  const LyricsResult({
    required this.source,
    required this.lines,
    this.isSynced = false,
  });

  bool get hasWordTiming => lines.any((l) => l.words.isNotEmpty);
}

class StreamResolutionInfo {
  final String videoId;
  final String url;
  final Map<String, String> headers;
  final int kbps;
  final String mimeType;
  final String clientName;
  final double? loudnessDb;
  final int? contentLength;
  final bool isOffline;
  final int resolvedAtMs;

  const StreamResolutionInfo({
    required this.videoId,
    required this.url,
    this.headers = const {},
    this.kbps = 128,
    this.mimeType = 'audio/mp4',
    this.clientName = 'VISIONOS',
    this.loudnessDb,
    this.contentLength,
    this.isOffline = false,
    required this.resolvedAtMs,
  });

  String get codecLabel {
    if (isOffline) return 'Local';
    if (mimeType.contains('opus') || mimeType.contains('webm')) return 'Opus';
    if (mimeType.contains('mp4') || mimeType.contains('mp4a')) return 'AAC';
    if (mimeType.contains('flac')) return 'FLAC';
    return mimeType.split(';').first;
  }
}

class PlayHistoryEntry {
  final MusicTrack track;
  final int playedAtMs;
  final int playCount;

  const PlayHistoryEntry({
    required this.track,
    required this.playedAtMs,
    this.playCount = 1,
  });

  factory PlayHistoryEntry.fromJson(Map<String, dynamic> json) => PlayHistoryEntry(
        track: MusicTrack.fromJson((json['track'] as Map<String, dynamic>?) ?? const {}),
        playedAtMs: (json['playedAtMs'] as num?)?.toInt() ?? 0,
        playCount: (json['playCount'] as num?)?.toInt() ?? 1,
      );

  Map<String, dynamic> toJson() => {
        'track': track.toJson(),
        'playedAtMs': playedAtMs,
        'playCount': playCount,
      };
}

class DownloadTaskState {
  final MusicTrack track;
  final double progress;
  final bool isComplete;
  final String? filePath;
  final String? error;

  const DownloadTaskState({
    required this.track,
    this.progress = 0,
    this.isComplete = false,
    this.filePath,
    this.error,
  });
}

class MusicEqualizerPreset {
  final String name;
  final List<double> gainsDb; // 7-band reference curve scaled to device bands

  const MusicEqualizerPreset(this.name, this.gainsDb);

  static const List<MusicEqualizerPreset> presets = [
    MusicEqualizerPreset('Flat', [0, 0, 0, 0, 0, 0, 0]),
    MusicEqualizerPreset('Bass Boost', [6, 4, 1.5, 0, 0, 0, 0]),
    MusicEqualizerPreset('Vocal', [-3, -1.5, 1, 3.5, 3, 1, -1]),
    MusicEqualizerPreset('Acoustic', [3, 1.5, 0, 1.5, 2.5, 2, 1]),
    MusicEqualizerPreset('Pop', [1.5, 2.5, 0, -1, 1.5, 2.5, 1.5]),
    MusicEqualizerPreset('Rock', [4, 2.5, -1, -1.5, 1, 3, 3.5]),
    MusicEqualizerPreset('Electronic', [5, 3, -1, 0, 1, 3, 4]),
    MusicEqualizerPreset('Hip Hop', [6, 4, 0.5, -1, 0.5, 2, 2.5]),
    MusicEqualizerPreset('Jazz', [3, 1.5, 0, 1, 1.5, 2, 2.5]),
    MusicEqualizerPreset('Classical', [3, 2, 0, 0, 1, 2.5, 3]),
    MusicEqualizerPreset('Loudness', [6, 3.5, 0, -1.5, -1, 2, 5]),
    MusicEqualizerPreset('Late Night', [3, 1, 0, 1.5, 1, -1, -3]),
  ];

  /// Resamples the 7-band curve smoothly onto [bandCount] hardware EQ bands.
  List<double> sampleForBandCount(int bandCount) {
    if (bandCount <= 0) return const [];
    if (bandCount == gainsDb.length) return List<double>.from(gainsDb);
    if (bandCount == 1) return [gainsDb[gainsDb.length ~/ 2]];
    return List<double>.generate(bandCount, (i) {
      final t = i * (gainsDb.length - 1) / (bandCount - 1);
      final lo = t.floor();
      final hi = t.ceil();
      final frac = t - lo;
      return gainsDb[lo] * (1 - frac) + gainsDb[hi] * frac;
    });
  }
}

class MusicSettings {
  final int wifiMaxKbps;
  final int mobileMaxKbps;
  final int crossfadeSeconds;
  final bool skipSilence;
  final double playbackSpeed;
  final bool eqEnabled;
  final String eqPresetName;
  final List<double> eqBandsDb;
  final bool saveHistory;
  final bool normalizeAudio;

  const MusicSettings({
    this.wifiMaxKbps = 9999,
    this.mobileMaxKbps = 192,
    this.crossfadeSeconds = 0,
    this.skipSilence = false,
    this.playbackSpeed = 1.0,
    this.eqEnabled = false,
    this.eqPresetName = 'Flat',
    this.eqBandsDb = const [0, 0, 0, 0, 0],
    this.saveHistory = true,
    this.normalizeAudio = true,
  });

  MusicSettings copyWith({
    int? wifiMaxKbps,
    int? mobileMaxKbps,
    int? crossfadeSeconds,
    bool? skipSilence,
    double? playbackSpeed,
    bool? eqEnabled,
    String? eqPresetName,
    List<double>? eqBandsDb,
    bool? saveHistory,
    bool? normalizeAudio,
  }) {
    return MusicSettings(
      wifiMaxKbps: wifiMaxKbps ?? this.wifiMaxKbps,
      mobileMaxKbps: mobileMaxKbps ?? this.mobileMaxKbps,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      skipSilence: skipSilence ?? this.skipSilence,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      eqEnabled: eqEnabled ?? this.eqEnabled,
      eqPresetName: eqPresetName ?? this.eqPresetName,
      eqBandsDb: eqBandsDb ?? this.eqBandsDb,
      saveHistory: saveHistory ?? this.saveHistory,
      normalizeAudio: normalizeAudio ?? this.normalizeAudio,
    );
  }

  String toJsonString() => jsonEncode({
        'wifiMaxKbps': wifiMaxKbps,
        'mobileMaxKbps': mobileMaxKbps,
        'crossfadeSeconds': crossfadeSeconds,
        'skipSilence': skipSilence,
        'playbackSpeed': playbackSpeed,
        'eqEnabled': eqEnabled,
        'eqPresetName': eqPresetName,
        'eqBandsDb': eqBandsDb,
        'saveHistory': saveHistory,
        'normalizeAudio': normalizeAudio,
      });

  factory MusicSettings.fromJsonString(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return MusicSettings(
        wifiMaxKbps: (map['wifiMaxKbps'] as num?)?.toInt() ?? 9999,
        mobileMaxKbps: (map['mobileMaxKbps'] as num?)?.toInt() ?? 192,
        crossfadeSeconds: (map['crossfadeSeconds'] as num?)?.toInt() ?? 0,
        skipSilence: (map['skipSilence'] as bool?) ?? false,
        playbackSpeed: (map['playbackSpeed'] as num?)?.toDouble() ?? 1.0,
        eqEnabled: (map['eqEnabled'] as bool?) ?? false,
        eqPresetName: (map['eqPresetName'] as String?) ?? 'Flat',
        eqBandsDb: ((map['eqBandsDb'] as List?) ?? const [0, 0, 0, 0, 0])
            .map((e) => (e as num).toDouble())
            .toList(),
        saveHistory: (map['saveHistory'] as bool?) ?? true,
        normalizeAudio: (map['normalizeAudio'] as bool?) ?? true,
      );
    } catch (_) {
      return const MusicSettings();
    }
  }
}

/// Inserts a new tier item cleanly respecting BitChord's 3-tier queue ordering:
/// Current track -> User Queue -> Context -> Autoplay.
List<MusicTrack> insertIntoTieredQueue({
  required List<MusicTrack> queue,
  required int currentIndex,
  required MusicTrack track,
  bool playNext = false,
}) {
  if (queue.isEmpty) {
    return [track.copyWith(queueTier: QueueTier.userQueue)];
  }
  final next = List<MusicTrack>.from(queue);
  final clamped = currentIndex.clamp(0, next.length - 1);
  final tagged = track.copyWith(queueTier: QueueTier.userQueue);
  if (playNext) {
    next.insert(clamped + 1, tagged);
    return next;
  }
  var insertAt = clamped + 1;
  while (insertAt < next.length && next[insertAt].queueTier == QueueTier.userQueue) {
    insertAt++;
  }
  next.insert(insertAt, tagged);
  return next;
}

