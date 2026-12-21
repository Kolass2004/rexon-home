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
  final String? thumbnailUrl;

  const MoodGenreTile({
    required this.title,
    required this.browseId,
    this.params,
    this.stripeColor = 0xFF3E8BFF,
    this.thumbnailUrl,
  });

  MoodGenreTile copyWith({String? thumbnailUrl}) => MoodGenreTile(
        title: title,
        browseId: browseId,
        params: params,
        stripeColor: stripeColor,
        thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      );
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

  MusicExploreFeed copyWith({
    List<MusicShelf>? shelves,
    List<MoodGenreTile>? moodsAndGenres,
  }) =>
      MusicExploreFeed(
        shelves: shelves ?? this.shelves,
        moodsAndGenres: moodsAndGenres ?? this.moodsAndGenres,
      );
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

enum LyricsProviderStatus { notFetched, fetching, found, notFound }

/// All lyric databases supported by Rexon Music, ordered in BitChord's default
/// priority sequence. Persisted by [name] in settings.
enum MusicLyricsSource {
  lrcRed(
    label: 'lrc.red',
    detail: 'Apple timings by recording, syllable by syllable',
    wordSynced: true,
  ),
  biniLyrics(
    label: 'BiniLyrics',
    detail: 'Apple Music timings matched on the recording itself (ISRC)',
    wordSynced: true,
  ),
  betterLyrics(
    label: 'BetterLyrics',
    detail: 'Apple Music timings, word by word',
    wordSynced: true,
  ),
  betterLyricsPortato(
    label: 'BetterLyrics Portato',
    detail: 'QQ Music karaoke timings through BetterLyrics',
    wordSynced: true,
  ),
  lyricsPlus(
    label: 'LyricsPlus',
    detail: 'Syllable by syllable on community mirrors',
    wordSynced: true,
  ),
  simpMusic(
    label: 'SimpMusic',
    detail: 'Matched on the exact video ID',
    wordSynced: true,
  ),
  unison(
    label: 'Unison',
    detail: 'Community-contributed lyrics for rare & indie tracks',
    wordSynced: true,
  ),
  youtubeTranscript(
    label: 'YouTube captions',
    detail: 'Timed captions matched to the exact playing video',
    wordSynced: false,
  ),
  youtubeMusic(
    label: 'YouTube Music',
    detail: 'Timed or plain lyrics from the playing track',
    wordSynced: false,
  ),
  kugou(
    label: 'KuGou',
    detail: 'Whole lines, strong outside the English catalogue',
    wordSynced: false,
  ),
  lrclib(
    label: 'LRCLIB',
    detail: 'Whole lines, fast and reliable community archive',
    wordSynced: false,
  ),
  genius(
    label: 'Genius',
    detail: 'Plain-text web fallback with massive catalogue',
    wordSynced: false,
  );

  final String label;
  final String detail;
  final bool wordSynced;

  const MusicLyricsSource({
    required this.label,
    required this.detail,
    required this.wordSynced,
  });

  static List<String> get defaultOrderIds =>
      values.map((s) => s.name).toList(growable: false);

  static Set<String> get defaultEnabledIds =>
      values.map((s) => s.name).toSet();

  static MusicLyricsSource? fromName(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return null;
  }

  /// Resolves a saved priority list so newly added sources land cleanly in
  /// default priority order without disturbing saved choices.
  static List<MusicLyricsSource> ordered(List<String> savedNames) {
    final result = <MusicLyricsSource>[];
    for (final n in savedNames) {
      final parsed = fromName(n);
      if (parsed != null && !result.contains(parsed)) {
        result.add(parsed);
      }
    }
    for (final s in values) {
      if (!result.contains(s)) {
        result.add(s);
      }
    }
    return result;
  }

  static Set<MusicLyricsSource> enabledSet(Set<String> savedNames) {
    final out = savedNames
        .map(fromName)
        .whereType<MusicLyricsSource>()
        .toSet();
    return out.isEmpty ? values.toSet() : out;
  }
}

class LyricsResult {
  final String source;
  final MusicLyricsSource? sourceType;
  final List<LyricLine> lines;
  final bool isSynced;

  const LyricsResult({
    required this.source,
    this.sourceType,
    required this.lines,
    this.isSynced = false,
  });

  bool get hasWordTiming => lines.any((l) => l.words.isNotEmpty);
}

enum MusicStreamSourceKind { youtube, jiosaavn, addon, local }

enum MusicAudioQuality {
  low(
    label: 'Low',
    detail: '~64 kbps · smallest download',
    hourly: '29 MB/hr',
    maxKbps: 96,
    permitsJioSaavn: false,
    permitsAddons: false,
  ),
  medium(
    label: 'Medium',
    detail: 'Best available · ~171 kbps Opus',
    hourly: '77 MB/hr',
    maxKbps: 192,
    permitsJioSaavn: false,
    permitsAddons: false,
  ),
  high(
    label: 'High',
    detail: 'JioSaavn up to 320kbps, YouTube fallback',
    hourly: '144 MB/hr',
    maxKbps: 320,
    permitsJioSaavn: true,
    permitsAddons: false,
  ),
  lossless(
    label: 'Lossless',
    detail: 'Your addons + JioSaavn, bit-exact where available',
    hourly: '300+ MB/hr',
    maxKbps: 9999,
    permitsJioSaavn: true,
    permitsAddons: true,
  );

  final String label;
  final String detail;
  final String hourly;
  final int maxKbps;
  final bool permitsJioSaavn;
  final bool permitsAddons;

  const MusicAudioQuality({
    required this.label,
    required this.detail,
    required this.hourly,
    required this.maxKbps,
    required this.permitsJioSaavn,
    required this.permitsAddons,
  });

  String get hourlyDetail => '$detail · $hourly';

  static MusicAudioQuality fromNameOrKbps(String? name, int? legacyKbps) {
    if (name != null) {
      for (final v in values) {
        if (v.name == name) return v;
      }
    }
    if (legacyKbps != null) {
      if (legacyKbps >= 9000) return MusicAudioQuality.lossless;
      if (legacyKbps >= 256) return MusicAudioQuality.high;
      if (legacyKbps >= 128) return MusicAudioQuality.medium;
      return MusicAudioQuality.low;
    }
    return MusicAudioQuality.lossless;
  }
}

class MusicAddonConfig {
  final String id;
  final String url;
  final String label;
  final bool enabled;
  final bool checkValidLossless;
  final bool supportsLossless;

  const MusicAddonConfig({
    required this.id,
    required this.url,
    this.label = '',
    this.enabled = true,
    this.checkValidLossless = true,
    this.supportsLossless = true,
  });

  String get displayLabel {
    final trimmed = label.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final host = Uri.tryParse(url)?.host.replaceFirst('www.', '') ?? '';
    return host.isNotEmpty ? host : url;
  }

  MusicAddonConfig copyWith({
    String? id,
    String? url,
    String? label,
    bool? enabled,
    bool? checkValidLossless,
    bool? supportsLossless,
  }) {
    return MusicAddonConfig(
      id: id ?? this.id,
      url: url ?? this.url,
      label: label ?? this.label,
      enabled: enabled ?? this.enabled,
      checkValidLossless: checkValidLossless ?? this.checkValidLossless,
      supportsLossless: supportsLossless ?? this.supportsLossless,
    );
  }

  factory MusicAddonConfig.fromJson(Map<String, dynamic> json) =>
      MusicAddonConfig(
        id: (json['id'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        enabled: (json['enabled'] as bool?) ?? true,
        checkValidLossless: (json['checkValidLossless'] as bool?) ?? true,
        supportsLossless: (json['supportsLossless'] as bool?) ?? true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'label': label,
        'enabled': enabled,
        'checkValidLossless': checkValidLossless,
        'supportsLossless': supportsLossless,
      };
}

class StreamResolutionInfo {
  final String videoId;
  final String url;
  final Map<String, String> headers;
  final int kbps;
  final String mimeType;
  final String clientName;
  final MusicStreamSourceKind sourceKind;
  final String? sourceLabel;
  final bool isLossless;
  final int? sampleRateHz;
  final int? bitDepth;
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
    this.sourceKind = MusicStreamSourceKind.youtube,
    this.sourceLabel,
    this.isLossless = false,
    this.sampleRateHz,
    this.bitDepth,
    this.loudnessDb,
    this.contentLength,
    this.isOffline = false,
    required this.resolvedAtMs,
  });

  bool get isHiResLossless =>
      isLossless && ((bitDepth ?? 16) > 16 || (sampleRateHz ?? 44100) > 48000);

  bool get isHighQuality =>
      !isLossless &&
      (sourceKind == MusicStreamSourceKind.jiosaavn || kbps >= 192);

  String get qualityBadgeText {
    if (isHiResLossless) return 'Hi-Res Lossless';
    if (isLossless) return 'Lossless';
    if (isOffline) return 'Downloaded';
    if (isHighQuality || kbps >= 120) return 'High quality';
    return 'Low';
  }

  String? get technicalSpecText {
    if (isLossless) {
      final bd = bitDepth ?? 16;
      final khz = ((sampleRateHz ?? 44100) / 1000.0);
      final khzText = khz == khz.roundToDouble()
          ? '${khz.round()} kHz'
          : '${khz.toStringAsFixed(1)} kHz';
      return '$bd-bit/$khzText ${codecLabel.toUpperCase()}';
    }
    return null;
  }

  String get codecLabel {
    if (mimeType.contains('flac')) return 'FLAC';
    if (mimeType.contains('alac')) return 'ALAC';
    if (mimeType.contains('wav')) return 'WAV';
    if (isOffline) return 'Local';
    if (mimeType.contains('opus') || mimeType.contains('webm')) return 'Opus';
    if (mimeType.contains('mp4') || mimeType.contains('mp4a')) return 'AAC';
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
  final MusicAudioQuality wifiQuality;
  final MusicAudioQuality cellularQuality;
  final int crossfadeSeconds;
  final bool skipSilence;
  final double playbackSpeed;
  final bool eqEnabled;
  final String eqPresetName;
  final List<double> eqBandsDb;
  final bool saveHistory;
  final bool normalizeAudio;
  final bool jiosaavnEnabled;
  final List<MusicAddonConfig> addons;
  final bool autoplayEnabled;
  final bool automixEnabled;
  final List<String> lyricsSourceOrder;
  final Set<String> enabledLyricsSources;
  final bool prioritizeSyllableSync;

  const MusicSettings({
    this.wifiQuality = MusicAudioQuality.lossless,
    this.cellularQuality = MusicAudioQuality.high,
    this.crossfadeSeconds = 0,
    this.skipSilence = false,
    this.playbackSpeed = 1.0,
    this.eqEnabled = false,
    this.eqPresetName = 'Flat',
    this.eqBandsDb = const [0, 0, 0, 0, 0],
    this.saveHistory = true,
    this.normalizeAudio = true,
    this.jiosaavnEnabled = true,
    this.addons = const [],
    this.autoplayEnabled = true,
    this.automixEnabled = false,
    this.lyricsSourceOrder = const [
      'lrcRed',
      'biniLyrics',
      'betterLyrics',
      'betterLyricsPortato',
      'lyricsPlus',
      'simpMusic',
      'unison',
      'youtubeTranscript',
      'youtubeMusic',
      'kugou',
      'lrclib',
      'genius',
    ],
    this.enabledLyricsSources = const {
      'lrcRed',
      'biniLyrics',
      'betterLyrics',
      'betterLyricsPortato',
      'lyricsPlus',
      'simpMusic',
      'unison',
      'youtubeTranscript',
      'youtubeMusic',
      'kugou',
      'lrclib',
      'genius',
    },
    this.prioritizeSyllableSync = false,
  });

  int get wifiMaxKbps => wifiQuality.maxKbps;
  int get mobileMaxKbps => cellularQuality.maxKbps;

  MusicSettings copyWith({
    MusicAudioQuality? wifiQuality,
    MusicAudioQuality? cellularQuality,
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
    bool? jiosaavnEnabled,
    List<MusicAddonConfig>? addons,
    bool? autoplayEnabled,
    bool? automixEnabled,
    List<String>? lyricsSourceOrder,
    Set<String>? enabledLyricsSources,
    bool? prioritizeSyllableSync,
  }) {
    return MusicSettings(
      wifiQuality: wifiQuality ??
          (wifiMaxKbps != null
              ? MusicAudioQuality.fromNameOrKbps(null, wifiMaxKbps)
              : this.wifiQuality),
      cellularQuality: cellularQuality ??
          (mobileMaxKbps != null
              ? MusicAudioQuality.fromNameOrKbps(null, mobileMaxKbps)
              : this.cellularQuality),
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      skipSilence: skipSilence ?? this.skipSilence,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      eqEnabled: eqEnabled ?? this.eqEnabled,
      eqPresetName: eqPresetName ?? this.eqPresetName,
      eqBandsDb: eqBandsDb ?? this.eqBandsDb,
      saveHistory: saveHistory ?? this.saveHistory,
      normalizeAudio: normalizeAudio ?? this.normalizeAudio,
      jiosaavnEnabled: jiosaavnEnabled ?? this.jiosaavnEnabled,
      addons: addons ?? this.addons,
      autoplayEnabled: autoplayEnabled ?? this.autoplayEnabled,
      automixEnabled: automixEnabled ?? this.automixEnabled,
      lyricsSourceOrder: lyricsSourceOrder ?? this.lyricsSourceOrder,
      enabledLyricsSources: enabledLyricsSources ?? this.enabledLyricsSources,
      prioritizeSyllableSync:
          prioritizeSyllableSync ?? this.prioritizeSyllableSync,
    );
  }

  String toJsonString() => jsonEncode({
        'wifiQuality': wifiQuality.name,
        'cellularQuality': cellularQuality.name,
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
        'jiosaavnEnabled': jiosaavnEnabled,
        'addons': addons.map((a) => a.toJson()).toList(),
        'autoplayEnabled': autoplayEnabled,
        'automixEnabled': automixEnabled,
        'lyricsSourceOrder': lyricsSourceOrder,
        'enabledLyricsSources': enabledLyricsSources.toList(),
        'prioritizeSyllableSync': prioritizeSyllableSync,
      });

  factory MusicSettings.fromJsonString(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final savedOrder = ((map['lyricsSourceOrder'] as List?) ?? const [])
          .map((e) => '$e')
          .toList();
      final savedEnabled = ((map['enabledLyricsSources'] as List?) ?? const [])
          .map((e) => '$e')
          .toSet();
      final rawAddons = (map['addons'] as List?) ?? const [];
      final parsedAddons = rawAddons
          .whereType<Map>()
          .map((m) => MusicAddonConfig.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      return MusicSettings(
        wifiQuality: MusicAudioQuality.fromNameOrKbps(
          map['wifiQuality']?.toString(),
          (map['wifiMaxKbps'] as num?)?.toInt(),
        ),
        cellularQuality: MusicAudioQuality.fromNameOrKbps(
          map['cellularQuality']?.toString(),
          (map['mobileMaxKbps'] as num?)?.toInt(),
        ),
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
        jiosaavnEnabled: (map['jiosaavnEnabled'] as bool?) ?? true,
        addons: parsedAddons,
        autoplayEnabled: (map['autoplayEnabled'] as bool?) ?? true,
        automixEnabled: (map['automixEnabled'] as bool?) ?? false,
        lyricsSourceOrder: savedOrder.isNotEmpty
            ? savedOrder
            : MusicLyricsSource.defaultOrderIds,
        enabledLyricsSources: savedEnabled.isNotEmpty
            ? savedEnabled
            : MusicLyricsSource.defaultEnabledIds,
        prioritizeSyllableSync:
            (map['prioritizeSyllableSync'] as bool?) ?? false,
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

