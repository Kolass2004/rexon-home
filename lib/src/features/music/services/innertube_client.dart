import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/yt_music_auth_service.dart';

const String kYtMusicBase = 'https://music.youtube.com/youtubei/v1';
const String kWebRemixClientId = '67';
const String kWebRemixVersionDefault = '1.20260401.03.00';
const String kAndroidMusicClientId = '21';
const String kAndroidMusicVersion = '7.29.52';
const String kWebUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';
const String kAndroidMusicUserAgent =
    'com.google.android.apps.youtube.music/7.29.52 (Linux; U; Android 14; en_US) gzip';

class InnertubeSessionScope {
  final String? dataSyncId;
  final String? pageId;
  final String authUser;
  final String? clientVersion;

  const InnertubeSessionScope({
    this.dataSyncId,
    this.pageId,
    this.authUser = '0',
    this.clientVersion,
  });
}

class InnertubeClient {
  InnertubeClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              sendTimeout: const Duration(seconds: 15),
              responseType: ResponseType.json,
            ));

  final Dio _dio;
  String? _cookie;
  String? _visitorData;
  InnertubeSessionScope? _scope;
  String? _overridePageId;
  String? _overrideDataSyncId;
  String? _overrideAuthUser;
  Future<void>? _scopeFetchInFlight;

  String currentLanguage = 'en';
  String currentRegion = 'IN';

  bool get isSignedIn => hasSapisidCookie(_cookie);
  String? get currentCookie => _cookie;
  String? get currentVisitorData => _visitorData;
  String get currentAuthUser => _effectiveAuthUser;

  void configureSession(MusicAccountSession? session) {
    if (session == null || !hasSapisidCookie(session.cookie)) {
      _cookie = null;
      _scope = null;
      _overridePageId = null;
      _overrideDataSyncId = null;
      _overrideAuthUser = null;
      _visitorData = null;
      return;
    }
    final changed = _cookie != session.cookie;
    _cookie = session.cookie;
    if (changed) {
      _scope = null;
    }
    if (session.visitorData != null && session.visitorData!.isNotEmpty) {
      _visitorData = session.visitorData;
    }
    if (session.pageId != null || session.dataSyncId != null) {
      _overridePageId = session.pageId;
      _overrideDataSyncId = session.dataSyncId;
      _overrideAuthUser = session.authUser;
      _scope = InnertubeSessionScope(
        dataSyncId: session.dataSyncId,
        pageId: session.pageId,
        authUser: session.authUser ?? '0',
        clientVersion: session.clientVersion,
      );
    }
  }

  void selectChannel({
    String? pageId,
    String? dataSyncId,
    String? authUser,
  }) {
    _overridePageId = pageId;
    _overrideDataSyncId = dataSyncId;
    _overrideAuthUser = authUser;
  }

  String get _webRemixVersion =>
      _scope?.clientVersion ?? kWebRemixVersionDefault;

  String? get _effectivePageId =>
      (_overridePageId != null || _overrideDataSyncId != null)
          ? _overridePageId
          : _scope?.pageId;

  String? get _effectiveDataSyncId =>
      (_overridePageId != null || _overrideDataSyncId != null)
          ? _overrideDataSyncId
          : _scope?.dataSyncId;

  String get _effectiveAuthUser =>
      _overrideAuthUser ?? _scope?.authUser ?? '0';

  Future<String?> ensureVisitorData() async {
    if (_visitorData != null && _visitorData!.isNotEmpty) return _visitorData;
    try {
      final resp = await _dio.get<String>(
        '$kYtMusicOrigin/sw.js_data',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'User-Agent': kWebUserAgent},
        ),
      );
      final body = resp.data ?? '';
      final match = RegExp(r'Cg[A-Za-z0-9_%-]{20,}').firstMatch(body);
      if (match != null) {
        _visitorData = match.group(0);
      }
    } catch (_) {}
    return _visitorData;
  }

  Future<void> ensureSessionScope() async {
    final c = _cookie;
    if (c == null || _scope != null) return;
    if (_scopeFetchInFlight != null) {
      await _scopeFetchInFlight;
      return;
    }
    _scopeFetchInFlight = _fetchSessionScope(c).whenComplete(() {
      _scopeFetchInFlight = null;
    });
    await _scopeFetchInFlight;
  }

  Future<void> _fetchSessionScope(String sessionCookie) async {
    try {
      final headers = <String, dynamic>{
        'User-Agent': kWebUserAgent,
        'Accept-Language': currentLanguage,
        'Cookie': sessionCookie,
      };
      final sapisid = extractSapisidFromCookie(sessionCookie);
      if (sapisid != null) {
        headers['Authorization'] = computeSapisidHash(sapisid);
      }
      final resp = await _dio.get<String>(
        '$kYtMusicOrigin/',
        options: Options(responseType: ResponseType.plain, headers: headers),
      );
      final html = resp.data ?? '';
      final loggedIn = RegExp(r'"LOGGED_IN"\s*:\s*(true|false)').firstMatch(html)?.group(1) == 'true';
      final clientVer = RegExp(r'"INNERTUBE_CLIENT_VERSION"\s*:\s*"([^"]+)"').firstMatch(html)?.group(1);
      if (!loggedIn) {
        _scope = InnertubeSessionScope(clientVersion: clientVer);
        return;
      }
      final pageId = RegExp(r'"DELEGATED_SESSION_ID"\s*:\s*"([^"]+)"').firstMatch(html)?.group(1);
      final rawSync = RegExp(r'"DATASYNC_ID"\s*:\s*"([^"]+)"').firstMatch(html)?.group(1);
      final dataSyncId = pageId ?? normalizeDataSyncId(rawSync);
      final authUser = RegExp(r'"SESSION_INDEX"\s*:\s*"?(\d+)').firstMatch(html)?.group(1) ?? '0';
      final vd = RegExp(r'"VISITOR_DATA"\s*:\s*"([^"]+)"').firstMatch(html)?.group(1);
      if (vd != null && vd.isNotEmpty) {
        _visitorData = vd;
      }
      if (_cookie == sessionCookie) {
        _scope = InnertubeSessionScope(
          dataSyncId: dataSyncId,
          pageId: pageId,
          authUser: authUser,
          clientVersion: clientVer,
        );
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>> postMusic(
    String endpoint, {
    Map<String, String> query = const {},
    Map<String, dynamic> bodyExtras = const {},
    bool anonymous = false,
    bool mobileClient = false,
  }) async {
    if (!anonymous && _cookie != null) {
      await ensureSessionScope();
    }
    await ensureVisitorData();

    final clientName = mobileClient ? 'ANDROID_MUSIC' : 'WEB_REMIX';
    final clientId = mobileClient ? kAndroidMusicClientId : kWebRemixClientId;
    final clientVersion = mobileClient ? kAndroidMusicVersion : _webRemixVersion;

    final headers = <String, dynamic>{
      'Content-Type': 'application/json',
      'User-Agent': mobileClient ? kAndroidMusicUserAgent : kWebUserAgent,
      'Accept-Language': currentLanguage,
      'X-Origin': kYtMusicOrigin,
      'Origin': kYtMusicOrigin,
      'Referer': '$kYtMusicOrigin/',
      'X-YouTube-Client-Name': clientId,
      'X-YouTube-Client-Version': clientVersion,
      if (_visitorData != null) 'X-Goog-Visitor-Id': _visitorData,
    };

    if (!anonymous && !mobileClient && _cookie != null) {
      headers['Cookie'] = _cookie;
      headers['X-Goog-AuthUser'] = _effectiveAuthUser;
      final pageId = _effectivePageId;
      if (pageId != null && pageId.isNotEmpty) {
        headers['X-Goog-PageId'] = pageId;
      }
      final sapisid = extractSapisidFromCookie(_cookie);
      if (sapisid != null) {
        headers['Authorization'] = computeSapisidHash(sapisid);
      }
    }

    final clientBlock = <String, dynamic>{
      'clientName': clientName,
      'clientVersion': clientVersion,
      'hl': currentLanguage,
      'gl': currentRegion,
      if (mobileClient) ...{
        'androidSdkVersion': 34,
        'osName': 'Android',
        'osVersion': '14',
      },
      if (_visitorData != null) 'visitorData': _visitorData,
    };

    final userBlock = <String, dynamic>{
      'lockedSafetyMode': false,
      if (!anonymous && !mobileClient && _effectiveDataSyncId != null)
        'onBehalfOfUser': _effectiveDataSyncId,
    };

    final payload = <String, dynamic>{
      'context': {
        'client': clientBlock,
        'user': userBlock,
        'request': {'useSsl': true},
      },
      ...bodyExtras,
    };

    final resp = await _dio.post<dynamic>(
      '$kYtMusicBase/$endpoint',
      queryParameters: {
        'prettyPrint': 'false',
        'hl': currentLanguage,
        ...query,
      },
      data: payload,
      options: Options(headers: headers),
    );

    final map = _asMap(resp.data);
    final respVd = _asMap(map['responseContext'])['visitorData'] as String?;
    if ((_visitorData == null || _visitorData!.isEmpty) &&
        respVd != null &&
        respVd.isNotEmpty) {
      _visitorData = respVd;
    }
    return map;
  }

  // ── Feeds & Browse ─────────────────────────────────────────────────────────

  Future<MusicHomeFeed> fetchHome({String? chipParams}) async {
    final json = await postMusic(
      'browse',
      bodyExtras: {
        'browseId': 'FEmusic_home',
        if (chipParams != null && chipParams.isNotEmpty) 'params': chipParams,
      },
    );
    return parseMusicHomeFeed(json);
  }

  /// Timed video captions used as a lyric fallback on uploaded tracks.
  Future<Map<String, dynamic>> fetchTranscript(String videoId) async {
    final idBytes = utf8.encode(videoId);
    final proto = <int>[10, idBytes.length, ...idBytes];
    return postMusic(
      'get_transcript',
      anonymous: true,
      bodyExtras: {'params': base64.encode(proto)},
    );
  }

  Future<MusicHomeFeed> fetchHomeContinuation(String token) async {
    final json = await postMusic(
      'browse',
      query: {'ctoken': token, 'continuation': token, 'type': 'next'},
      bodyExtras: {'continuation': token},
    );
    return parseMusicHomeFeed(json);
  }

  final Map<String, List<MusicShelf>> _moodShelfCache = {};

  Future<MusicExploreFeed> fetchExplore() async {
    final results = await Future.wait([
      postMusic('browse', bodyExtras: {'browseId': 'FEmusic_explore'}),
      postMusic('browse', bodyExtras: {'browseId': 'FEmusic_moods_and_genres'})
          .catchError((_) => const <String, dynamic>{}),
    ]);
    final primary = parseMusicExploreFeed(results[0]);
    final fullMoods = parseMusicExploreFeed(results[1]).moodsAndGenres;

    // Deduplicate Moods & Genres while excluding self-link hub button
    final seen = <String>{};
    final combinedMoods = <MoodGenreTile>[];
    for (final m in [...primary.moodsAndGenres, ...fullMoods]) {
      if (m.browseId == 'FEmusic_moods_and_genres') continue;
      final key = '${m.browseId}|${m.params ?? ''}';
      if (seen.add(key)) {
        combinedMoods.add(m);
      }
    }
    return MusicExploreFeed(
      shelves: primary.shelves,
      moodsAndGenres: combinedMoods,
    );
  }

  Future<List<MusicShelf>> fetchMoodGenreBrowse(
    String browseId, {
    String? params,
  }) async {
    final key = '$browseId:${params ?? ''}';
    final cached = _moodShelfCache[key];
    if (cached != null) return cached;
    final json = await postMusic(
      'browse',
      bodyExtras: {
        'browseId': browseId,
        if (params != null && params.isNotEmpty) 'params': params,
      },
    );
    final shelves = parseShelvesFromDocument(json);
    _moodShelfCache[key] = shelves;
    return shelves;
  }

  /// Fetches the first real playlist/album cover for a Mood/Genre category card.
  Future<String?> fetchMoodGenreThumbnail(
    String browseId, {
    String? params,
  }) async {
    try {
      final shelves = await fetchMoodGenreBrowse(browseId, params: params);
      for (final shelf in shelves) {
        for (final item in shelf.items) {
          final t = item.thumbnailUrl;
          if (t != null && t.isNotEmpty) {
            return artworkAt(t, px: 544);
          }
        }
      }
    } catch (_) {}
    return null;
  }

  Future<MusicBrowseDetail> browse(String browseId, {String? params}) async {
    final json = await postMusic(
      'browse',
      bodyExtras: {
        'browseId': browseId,
        if (params != null && params.isNotEmpty) 'params': params,
      },
    );
    return parseMusicBrowseDetail(browseId, json);
  }

  Future<({List<MusicTrack> tracks, String? continuation})> browseTracksContinuation(
    String token,
  ) async {
    final json = await postMusic(
      'browse',
      query: {'ctoken': token, 'continuation': token, 'type': 'next'},
      bodyExtras: {'continuation': token},
    );
    final tracks = _extractTracksAnywhere(json);
    final nextToken = _findContinuation(json);
    return (tracks: tracks, continuation: nextToken);
  }

  // ── Search ─────────────────────────────────────────────────────────────────

  Future<List<String>> searchSuggestions(String input) async {
    if (input.trim().isEmpty) return const [];
    final json = await postMusic(
      'music/get_search_suggestions',
      bodyExtras: {'input': input},
      anonymous: true,
    );
    final suggestions = <String>[];
    for (final renderer in _findObjectsNamed(json, 'searchSuggestionRenderer')) {
      final runs = _asList(_asMap(renderer['suggestion'])['runs']);
      final text = runs.map((r) => _asMap(r)['text']?.toString() ?? '').join();
      if (text.trim().isNotEmpty && !suggestions.contains(text.trim())) {
        suggestions.add(text.trim());
      }
    }
    return suggestions;
  }

  Future<List<MusicShelf>> search(String query, {String? filterParams}) async {
    final json = await postMusic(
      'search',
      bodyExtras: {
        'query': query,
        if (filterParams != null && filterParams.isNotEmpty)
          'params': filterParams,
      },
      anonymous: _cookie == null,
    );
    return parseMusicSearchShelves(json);
  }

  // ── Library & History ──────────────────────────────────────────────────────

  Future<List<MusicShelfItem>> fetchLibrarySection(String browseId) async {
    final json = await postMusic(
      'browse',
      bodyExtras: {'browseId': browseId},
    );
    final shelves = parseShelvesFromDocument(json);
    final items = <MusicShelfItem>[];
    for (final shelf in shelves) {
      items.addAll(shelf.items);
    }
    if (items.isEmpty) {
      for (final track in _extractTracksAnywhere(json)) {
        items.add(MusicShelfItem(
          id: track.id,
          title: track.title,
          subtitle: track.artistText,
          thumbnailUrl: track.thumbnailUrl,
          type: track.isVideo ? MusicShelfItemType.video : MusicShelfItemType.song,
          track: track,
        ));
      }
    }
    return items;
  }

  Future<List<MusicTrack>> fetchLikedSongs() async {
    final detail = await browse('FEmusic_liked_videos');
    if (detail.tracks.isNotEmpty) return detail.tracks;
    final vllm = await browse('VLLM');
    return vllm.tracks;
  }

  Future<List<MusicTrack>> fetchYtHistory() async {
    final detail = await browse('FEmusic_history');
    if (detail.tracks.isNotEmpty) return detail.tracks;
    final tracks = <MusicTrack>[];
    for (final s in detail.shelves) {
      for (final item in s.items) {
        if (item.track != null) tracks.add(item.track!);
      }
    }
    return tracks;
  }

  // ── Watch Next & Radio Queue ───────────────────────────────────────────────

  Future<({List<MusicTrack> tracks, String? lyricsBrowseId, String? lyricsParams})>
      next({
    String? videoId,
    String? playlistId,
    String? params,
  }) async {
    final json = await postMusic(
      'next',
      bodyExtras: {
        'enablePersistentPlaylistPanel': true,
        'isAudioOnly': true,
        'videoId': ?videoId,
        'playlistId': ?playlistId,
        'params': ?params,
      },
    );
    final tracks = parseWatchNextTracks(json);
    String? lyricsBrowseId;
    String? lyricsParams;
    for (final tab in _findObjectsNamed(json, 'tabRenderer')) {
      final title = tab['title']?.toString().toLowerCase() ?? '';
      final endpoint = _findObjectsNamed(tab, 'browseEndpoint').firstOrNull;
      if (endpoint != null && title.contains('lyric')) {
        lyricsBrowseId = endpoint['browseId']?.toString();
        lyricsParams = endpoint['params']?.toString();
        break;
      }
    }
    if (lyricsBrowseId == null) {
      final tabs = _findObjectsNamed(json, 'tabRenderer').toList();
      if (tabs.length > 1) {
        final endpoint = _findObjectsNamed(tabs[1], 'browseEndpoint').firstOrNull;
        lyricsBrowseId = endpoint?['browseId']?.toString();
        lyricsParams = endpoint?['params']?.toString();
      }
    }
    return (
      tracks: tracks,
      lyricsBrowseId: lyricsBrowseId,
      lyricsParams: lyricsParams,
    );
  }

  // ── Mutations ──────────────────────────────────────────────────────────────

  Future<void> rateTrack(String videoId, MusicLikeStatus status) async {
    if (!isSignedIn) {
      throw StateError('Sign in to YouTube Music to like tracks');
    }
    final endpoint = switch (status) {
      MusicLikeStatus.like => 'like/like',
      MusicLikeStatus.dislike => 'like/dislike',
      MusicLikeStatus.indifferent => 'like/removelike',
    };
    final res = await postMusic(
      endpoint,
      bodyExtras: {
        'target': {'videoId': videoId},
      },
    );
    if (res.containsKey('error')) {
      throw StateError('YouTube Music refused rating');
    }
  }

  Future<void> ratePlaylist(String playlistId, bool saved) async {
    if (!isSignedIn) {
      throw StateError('Sign in to YouTube Music to save releases');
    }
    final res = await postMusic(
      saved ? 'like/like' : 'like/removelike',
      bodyExtras: {
        'target': {'playlistId': playlistId.replaceFirst(RegExp(r'^VL'), '')},
      },
    );
    if (res.containsKey('error')) {
      throw StateError('YouTube Music refused playlist save');
    }
  }

  Future<void> setSubscribed(String channelId, bool subscribed) async {
    if (!isSignedIn) {
      throw StateError('Sign in to YouTube Music to subscribe');
    }
    final res = await postMusic(
      subscribed ? 'subscription/subscribe' : 'subscription/unsubscribe',
      bodyExtras: {
        'channelIds': [channelId],
      },
    );
    if (res.containsKey('error')) {
      throw StateError('YouTube Music refused subscription change');
    }
  }

  Future<String?> createPlaylist(
    String title, {
    String privacyStatus = 'PRIVATE',
    List<String> videoIds = const [],
  }) async {
    if (!isSignedIn) {
      throw StateError('Sign in to YouTube Music to create playlists');
    }
    final res = await postMusic(
      'playlist/create',
      bodyExtras: {
        'title': title,
        'privacyStatus': privacyStatus,
        if (videoIds.isNotEmpty) 'videoIds': videoIds,
      },
    );
    return res['playlistId']?.toString();
  }

  Future<void> deletePlaylist(String playlistId) async {
    if (!isSignedIn) return;
    await postMusic(
      'playlist/delete',
      bodyExtras: {
        'playlistId': playlistId.replaceFirst(RegExp(r'^VL'), ''),
      },
    );
  }

  Future<void> addToPlaylist(String playlistId, List<String> videoIds) async {
    if (!isSignedIn) {
      throw StateError('Sign in to YouTube Music to edit playlists');
    }
    final cleanId = playlistId.replaceFirst(RegExp(r'^VL'), '');
    final res = await postMusic(
      'browse/edit_playlist',
      bodyExtras: {
        'playlistId': cleanId,
        'actions': videoIds
            .map((id) => {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': id})
            .toList(),
      },
    );
    final status = res['status']?.toString();
    if (status != null && status != 'STATUS_SUCCEEDED') {
      throw StateError('Could not add to playlist ($status)');
    }
  }

  Future<void> removeFromPlaylist(
    String playlistId, {
    required String videoId,
    required String setVideoId,
  }) async {
    if (!isSignedIn) return;
    await postMusic(
      'browse/edit_playlist',
      bodyExtras: {
        'playlistId': playlistId.replaceFirst(RegExp(r'^VL'), ''),
        'actions': [
          {
            'action': 'ACTION_REMOVE_VIDEO',
            'setVideoId': setVideoId,
            'removedVideoId': videoId,
          }
        ],
      },
    );
  }

  // ── Account Menu & Brand Channel Switcher ──────────────────────────────────

  Future<({String? name, String? handle, String? avatarUrl, List<YouTubeProfile> channels})>
      fetchAccountInfo() async {
    if (!isSignedIn) {
      return (name: null, handle: null, avatarUrl: null, channels: const <YouTubeProfile>[]);
    }
    String? name;
    String? handle;
    String? avatar;
    final channels = <YouTubeProfile>[];
    try {
      final menu = await postMusic('account/account_menu');
      for (final hdr in _findObjectsNamed(menu, 'activeAccountHeaderRenderer')) {
        name = _runsText(hdr['accountName']) ?? name;
        handle = _runsText(hdr['channelHandle']) ?? _runsText(hdr['email']) ?? handle;
        avatar = _bestThumbnail(_asList(_asMap(hdr['accountPhoto'])['thumbnails'])) ?? avatar;
      }
    } catch (_) {}

    try {
      final c = _cookie!;
      final sapisid = extractSapisidFromCookie(c);
      final resp = await _dio.get<String>(
        '$kYoutubeOrigin/getAccountSwitcherEndpoint',
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'User-Agent': kWebUserAgent,
            'Accept-Language': currentLanguage,
            'X-Origin': kYoutubeOrigin,
            'Referer': '$kYoutubeOrigin/',
            'Cookie': c,
            'X-Goog-AuthUser': _effectiveAuthUser,
            if (sapisid != null)
              'Authorization': computeSapisidHash(sapisid, origin: kYoutubeOrigin),
          },
        ),
      );
      var raw = resp.data ?? '';
      final marker = raw.indexOf(")]}'");
      if (marker >= 0) {
        raw = raw.substring(marker + 4).trim();
      }
      final parsed = jsonDecode(raw);
      for (final item in _findObjectsNamed(parsed, 'accountItemRenderer')) {
        final cName = _runsText(item['accountName']) ?? 'Channel';
        final cHandle = _runsText(item['accountByline']);
        final cAvatar = _bestThumbnail(_asList(_asMap(item['accountPhoto'])['thumbnails']));
        final selected = item['isSelected'] == true;
        final serviceEp = _asMap(item['serviceEndpoint']);
        final selectEp = _asMap(serviceEp['selectActiveIdentityEndpoint']);
        final tokens = _asList(selectEp['supportedTokens']);
        String? pageId;
        String? dataSyncId;
        String? authUser;
        for (final tok in tokens) {
          final m = _asMap(tok);
          final pageToken = _asMap(m['pageIdToken']);
          if (pageToken['pageId'] != null) {
            pageId = pageToken['pageId'].toString();
          }
          final syncToken = _asMap(m['datasyncIdToken']);
          if (syncToken['datasyncIdToken'] != null) {
            dataSyncId = syncToken['datasyncIdToken'].toString();
          }
          final sessionToken = _asMap(m['accountSigninToken']);
          if (sessionToken['sessionIndex'] != null) {
            authUser = sessionToken['sessionIndex'].toString();
          }
        }
        channels.add(YouTubeProfile(
          name: cName,
          handle: cHandle,
          avatarUrl: cAvatar,
          pageId: pageId,
          dataSyncId: dataSyncId ?? pageId,
          authUser: authUser ?? '0',
          isBrandAccount: pageId != null && pageId.isNotEmpty,
          isSelected: selected,
        ));
      }
    } catch (_) {}

    return (name: name, handle: handle, avatarUrl: avatar, channels: channels);
  }
}

// ── Clean, Testable Top-Level Innertube Parsers ──────────────────────────────

MusicHomeFeed parseMusicHomeFeed(Map<String, dynamic> doc) {
  final chips = <MusicChip>[];
  for (final chip in _findObjectsNamed(doc, 'chipCloudChipRenderer')) {
    final title = _runsText(chip['text']) ?? '';
    if (title.isEmpty) continue;
    final ep = _asMap(_asMap(chip['navigationEndpoint'])['browseEndpoint']);
    final params = ep['params']?.toString();
    chips.add(MusicChip(
      title: title,
      params: params,
      selected: chip['isSelected'] == true,
    ));
  }

  final shelves = parseShelvesFromDocument(doc);
  final continuation = _findContinuation(doc);
  return MusicHomeFeed(chips: chips, shelves: shelves, continuation: continuation);
}

MusicExploreFeed parseMusicExploreFeed(Map<String, dynamic> doc) {
  final shelves = parseShelvesFromDocument(doc);
  final moods = <MoodGenreTile>[];
  for (final nav in _findObjectsNamed(doc, 'musicNavigationButtonRenderer')) {
    final label = _runsText(nav['buttonText']) ?? '';
    final click = _asMap(nav['clickCommand']);
    final ep = _asMap(click['browseEndpoint']);
    final browseId = ep['browseId']?.toString() ?? '';
    final params = ep['params']?.toString();
    final stripe =
        (_asMap(nav['solid'])['leftStripeColor'] as num?)?.toInt() ?? 0xFF3E8BFF;
    if (label.isNotEmpty && browseId.isNotEmpty) {
      moods.add(MoodGenreTile(
        title: label,
        browseId: browseId,
        params: params,
        stripeColor: stripe,
      ));
    }
  }
  return MusicExploreFeed(shelves: shelves, moodsAndGenres: moods);
}

List<MusicShelf> parseMusicSearchShelves(Map<String, dynamic> doc) {
  final shelves = <MusicShelf>[];
  // Top Card result
  for (final card in _findObjectsNamed(doc, 'musicCardShelfRenderer')) {
    final headerTitle = _runsText(card['title']) ?? 'Top result';
    final sub = _runsText(card['subtitle']) ?? '';
    final thumb = _bestThumbnail(
      _asList(_asMap(_asMap(card['thumbnail'])['musicThumbnailRenderer'])['thumbnail']['thumbnails']),
    );
    final onTap = _asMap(card['onTap']);
    final watch = _asMap(onTap['watchEndpoint']);
    final browse = _asMap(onTap['browseEndpoint']);
    final items = <MusicShelfItem>[];
    if (watch['videoId'] != null) {
      final vid = watch['videoId'].toString();
      final track = MusicTrack(
        id: vid,
        title: headerTitle,
        artists: [MusicArtistRef(name: _extractPrimaryArtistFromSubtitle(sub))],
        thumbnailUrl: thumb,
      );
      items.add(MusicShelfItem(
        id: vid,
        title: headerTitle,
        subtitle: sub,
        thumbnailUrl: thumb,
        type: MusicShelfItemType.song,
        track: track,
      ));
    } else if (browse['browseId'] != null) {
      final bid = browse['browseId'].toString();
      items.add(MusicShelfItem(
        id: bid,
        title: headerTitle,
        subtitle: sub,
        thumbnailUrl: thumb,
        type: _inferTypeFromBrowseId(bid),
        browseId: bid,
        params: browse['params']?.toString(),
      ));
    }
    for (final nested in _asList(card['contents'])) {
      final nm = _asMap(nested);
      final item = nm.containsKey('musicMultiRowListItemRenderer')
          ? _parseMultiRowListItem(_asMap(nm['musicMultiRowListItemRenderer']))
          : _parseResponsiveListItem(_asMap(nm['musicResponsiveListItemRenderer']));
      if (item != null) items.add(item);
    }
    if (items.isNotEmpty) {
      shelves.add(MusicShelf(title: 'Top result', items: items));
    }
  }
  shelves.addAll(parseShelvesFromDocument(doc));
  return shelves;
}

MusicBrowseDetail parseMusicBrowseDetail(String browseId, Map<String, dynamic> doc) {
  String title = 'Collection';
  String subtitle = '';
  String description = '';
  String? thumbnailUrl;
  String? playlistId;
  String? radioPlaylistId;
  String? radioParams;
  String? channelId;
  bool isSaved = false;
  bool isSubscribed = false;
  final isArtist = browseId.startsWith('UC') || browseId.startsWith('MPAD');
  final isAlbum = browseId.startsWith('MPRE');
  final type = isArtist
      ? MusicBrowseType.artist
      : (isAlbum ? MusicBrowseType.album : MusicBrowseType.playlist);

  for (final key in [
    'musicResponsiveHeaderRenderer',
    'musicDetailHeaderRenderer',
    'musicImmersiveHeaderRenderer',
  ]) {
    final hdr = _findObjectsNamed(doc, key).firstOrNull;
    if (hdr == null) continue;
    title = _runsText(hdr['title']) ?? title;
    subtitle = [
      _runsText(hdr['straplineTextOne']),
      _runsText(hdr['subtitle']),
      _runsText(hdr['secondSubtitle']),
    ]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toSet()
        .join(' · ');
    description = _runsText(_asMap(hdr['description'])['musicDescriptionShelfRenderer']?['description']) ??
        _runsText(hdr['description']) ??
        description;
    thumbnailUrl ??= _extractThumb(hdr['thumbnail']);
    for (final subBtn in _findObjectsNamed(hdr, 'subscribeButtonRenderer')) {
      channelId = subBtn['channelId']?.toString();
      isSubscribed = subBtn['subscribed'] == true;
    }
    for (final toggle in _findObjectsNamed(hdr, 'toggleButtonRenderer')) {
      if (toggle['isToggled'] == true) isSaved = true;
    }
    break;
  }

  for (final watchEp in _findObjectsNamed(doc, 'watchPlaylistEndpoint')) {
    playlistId ??= watchEp['playlistId']?.toString();
    if (watchEp['params'] != null && radioParams == null) {
      radioPlaylistId = watchEp['playlistId']?.toString();
      radioParams = watchEp['params']?.toString();
    }
  }
  for (final watchEp in _findObjectsNamed(doc, 'watchEndpoint')) {
    playlistId ??= watchEp['playlistId']?.toString();
  }

  final tracks = _extractTracksAnywhere(doc, fallbackShowTitle: title);
  final shelves = parseShelvesFromDocument(doc);
  final continuation = _findContinuation(doc);

  return MusicBrowseDetail(
    browseId: browseId,
    playlistId: playlistId ?? (browseId.startsWith('VL') ? browseId.substring(2) : null),
    radioPlaylistId: radioPlaylistId,
    radioParams: radioParams,
    title: title,
    subtitle: subtitle,
    description: description,
    thumbnailUrl: thumbnailUrl ?? tracks.firstOrNull?.thumbnailUrl,
    type: type,
    tracks: tracks,
    shelves: shelves,
    isSaved: isSaved,
    isSubscribed: isSubscribed,
    channelId: channelId ?? (browseId.startsWith('UC') ? browseId : null),
    continuation: continuation,
  );
}

List<MusicShelf> parseShelvesFromDocument(Map<String, dynamic> doc) {
  final shelves = <MusicShelf>[];

  void addShelf({
    required String title,
    String? strapline,
    String? browseId,
    String? params,
    required List<dynamic> rawContents,
    bool isQuickPicks = false,
  }) {
    final items = <MusicShelfItem>[];
    for (final entry in rawContents) {
      final map = _asMap(entry);
      if (map.containsKey('musicTwoRowItemRenderer')) {
        final item = _parseTwoRowItem(_asMap(map['musicTwoRowItemRenderer']));
        if (item != null) items.add(item);
      } else if (map.containsKey('musicResponsiveListItemRenderer')) {
        final item = _parseResponsiveListItem(
          _asMap(map['musicResponsiveListItemRenderer']),
        );
        if (item != null) items.add(item);
      } else if (map.containsKey('musicMultiRowListItemRenderer')) {
        final item = _parseMultiRowListItem(
          _asMap(map['musicMultiRowListItemRenderer']),
        );
        if (item != null) items.add(item);
      }
    }
    if (items.isNotEmpty) {
      shelves.add(MusicShelf(
        title: title,
        strapline: strapline,
        browseId: browseId,
        params: params,
        items: items,
        isQuickPicks: isQuickPicks,
      ));
    }
  }

  for (final carousel in _findObjectsNamed(doc, 'musicCarouselShelfRenderer')) {
    final header = _asMap(_asMap(carousel['header'])['musicCarouselShelfBasicHeaderRenderer']);
    final title = _runsText(header['title']) ?? '';
    final strapline = _runsText(header['strapline']);
    final moreEp = _asMap(_asMap(header['moreContentButton'])['buttonRenderer'])['navigationEndpoint'];
    final browseEp = _asMap(_asMap(moreEp)['browseEndpoint']);
    addShelf(
      title: title.isEmpty ? 'Recommended' : title,
      strapline: strapline,
      browseId: browseEp['browseId']?.toString(),
      params: browseEp['params']?.toString(),
      rawContents: _asList(carousel['contents']),
      isQuickPicks: title.toLowerCase().contains('quick picks'),
    );
  }

  for (final shelf in _findObjectsNamed(doc, 'musicShelfRenderer')) {
    final title = _runsText(shelf['title']) ?? 'Songs';
    final bottomEp = _asMap(shelf['bottomEndpoint'])['browseEndpoint'];
    final browseEp = _asMap(bottomEp);
    addShelf(
      title: title,
      browseId: browseEp['browseId']?.toString(),
      params: browseEp['params']?.toString(),
      rawContents: _asList(shelf['contents']),
    );
  }

  for (final grid in _findObjectsNamed(doc, 'gridRenderer')) {
    final header = _asMap(_asMap(grid['header'])['gridHeaderRenderer']);
    final title = _runsText(header['title']) ?? 'Library';
    addShelf(
      title: title,
      rawContents: _asList(grid['items']),
    );
  }

  return shelves;
}

List<MusicTrack> parseWatchNextTracks(Map<String, dynamic> doc) {
  final tracks = <MusicTrack>[];
  final seenIds = <String>{};
  for (final renderer in _findObjectsNamed(doc, 'playlistPanelVideoRenderer')) {
    final videoId = renderer['videoId']?.toString() ?? '';
    if (videoId.isEmpty) continue;
    final title = _runsText(renderer['title']) ?? 'Untitled';
    final artistRuns = _asList(_asMap(renderer['longBylineText'])['runs']);
    final artists = <MusicArtistRef>[];
    String? album;
    String? albumId;

    var seenBullet = false;
    for (final run in artistRuns) {
      final rm = _asMap(run);
      final text = rm['text']?.toString() ?? '';
      if (text == ' • ' || text == ' · ') {
        seenBullet = true;
        continue;
      }
      final bid = _asMap(_asMap(rm['navigationEndpoint'])['browseEndpoint'])['browseId']
          ?.toString();
      if (!seenBullet && bid != null && (bid.startsWith('UC') || bid.startsWith('MPAD'))) {
        artists.add(MusicArtistRef(name: text, browseId: bid));
      } else if (bid != null && bid.startsWith('MPRE')) {
        album = text;
        albumId = bid;
      }
    }
    if (artists.isEmpty) {
      final shortByline = _runsText(renderer['shortBylineText']) ?? 'Artist';
      artists.add(MusicArtistRef(name: shortByline.split(' • ').first.trim()));
    }

    final durText = _runsText(renderer['lengthText']) ?? '';
    final thumb = _bestThumbnail(_asList(_asMap(renderer['thumbnail'])['thumbnails']));
    if (seenIds.add('$videoId:${tracks.length}')) {
      tracks.add(MusicTrack(
        id: videoId,
        title: title,
        artists: artists,
        album: album,
        albumId: albumId,
        durationSeconds: _parseDurationSeconds(durText),
        thumbnailUrl: thumb,
        queueTier: QueueTier.context,
      ));
    }
  }
  return tracks;
}

List<MusicTrack> _extractTracksAnywhere(dynamic node, {String? fallbackShowTitle}) {
  final tracks = <MusicTrack>[];
  final seenIds = <String>{};
  for (final r in _findObjectsNamed(node, 'musicResponsiveListItemRenderer')) {
    final item = _parseResponsiveListItem(r);
    if (item?.track != null && seenIds.add(item!.track!.id)) {
      tracks.add(item.track!);
    }
  }
  for (final r in _findObjectsNamed(node, 'musicMultiRowListItemRenderer')) {
    final item = _parseMultiRowListItem(r, fallbackShowTitle: fallbackShowTitle);
    if (item?.track != null && seenIds.add(item!.track!.id)) {
      tracks.add(item.track!);
    }
  }
  return tracks;
}

MusicShelfItem? _parseMultiRowListItem(
  Map<String, dynamic> r, {
  String? fallbackShowTitle,
}) {
  final title = _runsText(r['title']) ?? '';
  if (title.isEmpty) return null;

  final onTapWatch = _asMap(_asMap(r['onTap'])['watchEndpoint']);
  final overlayPlayEp = _asMap(
    _asMap(
      _asMap(
        _asMap(r['overlay'])['musicItemThumbnailOverlayRenderer'],
      )['content'],
    )['musicPlayButtonRenderer'],
  )['playNavigationEndpoint'];
  final overlayWatch = _asMap(_asMap(overlayPlayEp)['watchEndpoint']);
  var videoId =
      onTapWatch['videoId']?.toString() ?? overlayWatch['videoId']?.toString();
  if (videoId == null || videoId.isEmpty) {
    for (final w in _findObjectsNamed(r, 'watchEndpoint')) {
      final cand = w['videoId']?.toString();
      if (cand != null && cand.isNotEmpty) {
        videoId = cand;
        break;
      }
    }
  }
  if (videoId == null || videoId.isEmpty) return null;

  final showText = _runsText(r['secondTitle'])?.trim();
  final subtitleText = _runsText(r['subtitle'])?.trim();
  final displayArtist = (showText != null && showText.isNotEmpty)
      ? showText
      : ((fallbackShowTitle != null && fallbackShowTitle.isNotEmpty)
          ? fallbackShowTitle
          : (subtitleText != null && subtitleText.isNotEmpty
              ? _extractPrimaryArtistFromSubtitle(subtitleText)
              : 'Podcast'));

  final durRaw = _runsText(
        _asMap(_asMap(r['playbackProgress'])['musicPlaybackProgressRenderer'])
            ['durationText'],
      ) ??
      _runsText(r['subtitle']) ??
      '';
  final durationSeconds = _parseEpisodeRuntimeSeconds(durRaw);
  final thumb = _extractThumb(r['thumbnail']);

  final track = MusicTrack(
    id: videoId,
    title: title,
    artists: [MusicArtistRef(name: displayArtist)],
    durationSeconds: durationSeconds,
    thumbnailUrl: thumb,
    isPodcast: true,
    isExplicit: _findObjectsNamed(r['badges'], 'musicInlineBadgeRenderer').isNotEmpty,
  );
  return MusicShelfItem(
    id: videoId,
    title: title,
    subtitle: [
      if (subtitleText != null && subtitleText.isNotEmpty) subtitleText,
      if (showText != null && showText.isNotEmpty) showText,
    ].join(' · '),
    thumbnailUrl: thumb,
    type: MusicShelfItemType.podcast,
    track: track,
  );
}

int _parseEpisodeRuntimeSeconds(String text) {
  if (text.trim().isEmpty) return 0;
  final colonMatch = RegExp(r'\b(\d{1,2}:\d{2}(?::\d{2})?)\b').firstMatch(text);
  if (colonMatch != null) {
    return _parseDurationSeconds(colonMatch.group(1)!);
  }
  var seconds = 0;
  for (final m in RegExp(r'(\d+)\s*(hr|hour|hours|h|min|mins|minute|minutes|m|sec|secs|second|seconds|s)\b',
          caseSensitive: false)
      .allMatches(text)) {
    final val = int.tryParse(m.group(1) ?? '') ?? 0;
    final unit = (m.group(2) ?? '').toLowerCase();
    if (unit.startsWith('h')) {
      seconds += val * 3600;
    } else if (unit.startsWith('m')) {
      seconds += val * 60;
    } else {
      seconds += val;
    }
  }
  return seconds;
}

MusicShelfItem? _parseTwoRowItem(Map<String, dynamic> r) {
  final title = _runsText(r['title']) ?? '';
  if (title.isEmpty) return null;
  final subtitle = _runsText(r['subtitle']) ?? '';
  final thumb = _extractThumb(r['thumbnailRenderer']);
  final nav = _asMap(r['navigationEndpoint']);
  final watch = _asMap(nav['watchEndpoint']);
  final browse = _asMap(nav['browseEndpoint']);
  final watchPl = _asMap(nav['watchPlaylistEndpoint']);

  if (watch['videoId'] != null) {
    final vid = watch['videoId'].toString();
    final track = MusicTrack(
      id: vid,
      title: title,
      artists: [MusicArtistRef(name: _extractPrimaryArtistFromSubtitle(subtitle))],
      thumbnailUrl: thumb,
    );
    return MusicShelfItem(
      id: vid,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      type: MusicShelfItemType.song,
      track: track,
    );
  }

  final browseId = browse['browseId']?.toString();
  final playlistId = watchPl['playlistId']?.toString();
  final id = browseId ?? playlistId ?? title;
  return MusicShelfItem(
    id: id,
    title: title,
    subtitle: subtitle,
    thumbnailUrl: thumb,
    type: _inferTypeFromBrowseId(browseId ?? ''),
    browseId: browseId,
    params: browse['params']?.toString() ?? watchPl['params']?.toString(),
    playlistId: playlistId,
  );
}

MusicShelfItem? _parseResponsiveListItem(Map<String, dynamic> r) {
  final cols = _asList(r['flexColumns']);
  if (cols.isEmpty) return null;

  String colText(int idx) {
    if (idx >= cols.length) return '';
    final cell = _asMap(_asMap(cols[idx])['musicResponsiveListItemFlexColumnRenderer']);
    return _runsText(cell['text']) ?? '';
  }

  List<dynamic> colRuns(int idx) {
    if (idx >= cols.length) return const [];
    final cell = _asMap(_asMap(cols[idx])['musicResponsiveListItemFlexColumnRenderer']);
    return _asList(_asMap(cell['text'])['runs']);
  }

  final title = colText(0);
  if (title.isEmpty) return null;
  final subtitle = colText(1);
  final thumb = _extractThumb(r['thumbnail']);

  final overlay = _asMap(r['overlay']);
  final overlayPlay = _asMap(
    _asMap(overlay['musicItemThumbnailOverlayRenderer'])['content']?['musicPlayButtonRenderer'],
  );
  final playEp = _asMap(overlayPlay['playNavigationEndpoint']);
  final watchEp = _asMap(playEp['watchEndpoint']);
  final playlistPlayEp = _asMap(playEp['watchPlaylistEndpoint']);
  final navEp = _asMap(r['navigationEndpoint']);
  final navWatch = _asMap(navEp['watchEndpoint']);
  final navBrowse = _asMap(navEp['browseEndpoint']);

  final videoId = (watchEp['videoId'] ??
          navWatch['videoId'] ??
          _asMap(r['playlistItemData'])['videoId'])
      ?.toString();

  final setVideoId = _asMap(r['playlistItemData'])['playlistSetVideoId']?.toString();
  final browseId = navBrowse['browseId']?.toString();

  final artists = <MusicArtistRef>[];
  String? album;
  String? albumId;
  int durationSeconds = 0;

  for (final run in colRuns(1)) {
    final rm = _asMap(run);
    final text = rm['text']?.toString() ?? '';
    final bid = _asMap(_asMap(rm['navigationEndpoint'])['browseEndpoint'])['browseId']
        ?.toString();
    if (bid != null && (bid.startsWith('UC') || bid.startsWith('MPAD'))) {
      artists.add(MusicArtistRef(name: text, browseId: bid));
    } else if (bid != null && bid.startsWith('MPRE')) {
      album = text;
      albumId = bid;
    } else if (RegExp(r'^\d{1,2}:\d{2}(:\d{2})?$').hasMatch(text.trim())) {
      durationSeconds = _parseDurationSeconds(text.trim());
    }
  }
  final fixedCols = _asList(r['fixedColumns']);
  if (durationSeconds == 0 && fixedCols.isNotEmpty) {
    final fText = _runsText(
          _asMap(_asMap(fixedCols.first)['musicResponsiveListItemFixedColumnRenderer'])['text'],
        ) ??
        '';
    durationSeconds = _parseDurationSeconds(fText);
  }
  if (artists.isEmpty && subtitle.isNotEmpty) {
    artists.add(MusicArtistRef(name: _extractPrimaryArtistFromSubtitle(subtitle)));
  }

  if (videoId != null && videoId.isNotEmpty) {
    final track = MusicTrack(
      id: videoId,
      title: title,
      artists: artists,
      album: album,
      albumId: albumId,
      durationSeconds: durationSeconds,
      thumbnailUrl: thumb,
      setVideoId: setVideoId,
      isExplicit: _findObjectsNamed(r['badges'], 'musicInlineBadgeRenderer').isNotEmpty,
    );
    return MusicShelfItem(
      id: videoId,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      type: MusicShelfItemType.song,
      track: track,
    );
  }

  if (browseId != null || playlistPlayEp['playlistId'] != null) {
    final id = browseId ?? playlistPlayEp['playlistId']?.toString() ?? title;
    return MusicShelfItem(
      id: id,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: thumb,
      type: _inferTypeFromBrowseId(browseId ?? ''),
      browseId: browseId,
      params: navBrowse['params']?.toString(),
      playlistId: playlistPlayEp['playlistId']?.toString(),
    );
  }

  return null;
}

MusicShelfItemType _inferTypeFromBrowseId(String browseId) {
  if (browseId.startsWith('UC') || browseId.startsWith('MPAD')) {
    return MusicShelfItemType.artist;
  }
  if (browseId.startsWith('MPRE') || browseId.startsWith('OLAK')) {
    return MusicShelfItemType.album;
  }
  if (browseId.startsWith('VL') || browseId.startsWith('PL') || browseId.startsWith('RD')) {
    return MusicShelfItemType.playlist;
  }
  if (browseId.startsWith('MPSP')) {
    return MusicShelfItemType.podcast;
  }
  return MusicShelfItemType.playlist;
}

String _extractPrimaryArtistFromSubtitle(String subtitle) {
  if (subtitle.isEmpty) return 'Artist';
  final parts = subtitle.split(RegExp(r'\s*[•·]\s*'));
  for (final p in parts) {
    final t = p.trim();
    if (t.isEmpty) continue;
    final lower = t.toLowerCase();
    if (lower == 'song' ||
        lower == 'video' ||
        lower == 'album' ||
        lower == 'single' ||
        lower == 'ep' ||
        lower == 'playlist' ||
        lower.endsWith('views') ||
        lower.endsWith('plays')) {
      continue;
    }
    return t;
  }
  return parts.first.trim();
}

int _parseDurationSeconds(String text) {
  final parts = text.split(':').map((e) => int.tryParse(e.trim())).toList();
  if (parts.any((e) => e == null)) return 0;
  if (parts.length == 2) return parts[0]! * 60 + parts[1]!;
  if (parts.length == 3) return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
  return 0;
}

String? _findContinuation(dynamic doc) {
  for (final c in _findObjectsNamed(doc, 'nextContinuationData')) {
    final t = c['continuation']?.toString();
    if (t != null && t.isNotEmpty) return t;
  }
  for (final c in _findObjectsNamed(doc, 'continuationCommand')) {
    final t = c['token']?.toString();
    if (t != null && t.isNotEmpty) return t;
  }
  return null;
}

String? _extractThumb(dynamic node) {
  final m = _asMap(node);
  final musicThumb = _asMap(m['musicThumbnailRenderer']);
  final thumbs = _asList(
    musicThumb.isNotEmpty
        ? _asMap(musicThumb['thumbnail'])['thumbnails']
        : m['thumbnails'],
  );
  return _bestThumbnail(thumbs);
}

String? _bestThumbnail(List<dynamic> thumbs) {
  if (thumbs.isEmpty) return null;
  String? bestUrl;
  var bestWidth = -1;
  for (final t in thumbs) {
    final m = _asMap(t);
    final url = m['url']?.toString();
    final w = (m['width'] as num?)?.toInt() ?? 0;
    if (url != null && url.isNotEmpty && w >= bestWidth) {
      bestWidth = w;
      bestUrl = url.startsWith('//') ? 'https:$url' : url;
    }
  }
  return bestUrl;
}

String? _runsText(dynamic node) {
  final m = _asMap(node);
  if (m['simpleText'] is String) return m['simpleText'] as String;
  final runs = _asList(m['runs']);
  if (runs.isEmpty) return null;
  final out = runs.map((r) => _asMap(r)['text']?.toString() ?? '').join();
  return out.isEmpty ? null : out;
}

Iterable<Map<String, dynamic>> _findObjectsNamed(dynamic node, String key) sync* {
  if (node is Map) {
    for (final entry in node.entries) {
      if (entry.key == key && entry.value is Map) {
        yield _asMap(entry.value);
      }
      yield* _findObjectsNamed(entry.value, key);
    }
  } else if (node is List) {
    for (final item in node) {
      yield* _findObjectsNamed(item, key);
    }
  }
}

Map<String, dynamic> _asMap(dynamic v) =>
    v is Map<String, dynamic> ? v : (v is Map ? Map<String, dynamic>.from(v) : const {});

List<dynamic> _asList(dynamic v) => v is List ? v : const [];
