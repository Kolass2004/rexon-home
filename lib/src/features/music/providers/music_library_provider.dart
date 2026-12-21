import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/services/innertube_client.dart';
import 'package:rexon_home/src/features/music/services/stream_resolver.dart';
import 'package:rexon_home/src/features/music/services/yt_music_auth_service.dart';

class MusicLibraryState {
  final List<MusicAccountSession> accounts;
  final String? activeAccountId;
  final bool homeLoading;
  final String? homeError;
  final List<MusicChip> chips;
  final String? selectedChipParams;
  final List<MusicShelf> homeShelves;
  final String? homeContinuation;
  final bool homeLoadingMore;

  final bool exploreLoading;
  final MusicExploreFeed exploreFeed;

  final bool libraryLoading;
  final List<MusicShelfItem> playlists;
  final List<MusicShelfItem> albums;
  final List<MusicShelfItem> artists;
  final List<MusicTrack> likedSongs;
  final List<MusicTrack> ytHistory;
  final List<MusicTrack> downloadedTracks;
  final List<MusicTrack> localTracks;
  final Map<String, DownloadTaskState> activeDownloads;
  final List<String> searchHistory;

  const MusicLibraryState({
    this.accounts = const [],
    this.activeAccountId,
    this.homeLoading = false,
    this.homeError,
    this.chips = const [],
    this.selectedChipParams,
    this.homeShelves = const [],
    this.homeContinuation,
    this.homeLoadingMore = false,
    this.exploreLoading = false,
    this.exploreFeed = const MusicExploreFeed(),
    this.libraryLoading = false,
    this.playlists = const [],
    this.albums = const [],
    this.artists = const [],
    this.likedSongs = const [],
    this.ytHistory = const [],
    this.downloadedTracks = const [],
    this.localTracks = const [],
    this.activeDownloads = const {},
    this.searchHistory = const [],
  });

  MusicAccountSession? get activeAccount {
    if (accounts.isEmpty) return null;
    for (final a in accounts) {
      if (a.id == activeAccountId) return a;
    }
    return accounts.first;
  }

  bool get isYtMusicSignedIn => activeAccount != null;

  MusicLibraryState copyWith({
    List<MusicAccountSession>? accounts,
    String? activeAccountId,
    bool clearActiveAccount = false,
    bool? homeLoading,
    String? homeError,
    bool clearHomeError = false,
    List<MusicChip>? chips,
    String? selectedChipParams,
    bool clearSelectedChip = false,
    List<MusicShelf>? homeShelves,
    String? homeContinuation,
    bool clearHomeContinuation = false,
    bool? homeLoadingMore,
    bool? exploreLoading,
    MusicExploreFeed? exploreFeed,
    bool? libraryLoading,
    List<MusicShelfItem>? playlists,
    List<MusicShelfItem>? albums,
    List<MusicShelfItem>? artists,
    List<MusicTrack>? likedSongs,
    List<MusicTrack>? ytHistory,
    List<MusicTrack>? downloadedTracks,
    List<MusicTrack>? localTracks,
    Map<String, DownloadTaskState>? activeDownloads,
    List<String>? searchHistory,
  }) {
    return MusicLibraryState(
      accounts: accounts ?? this.accounts,
      activeAccountId: clearActiveAccount
          ? null
          : (activeAccountId ?? this.activeAccountId),
      homeLoading: homeLoading ?? this.homeLoading,
      homeError: clearHomeError ? null : (homeError ?? this.homeError),
      chips: chips ?? this.chips,
      selectedChipParams: clearSelectedChip
          ? null
          : (selectedChipParams ?? this.selectedChipParams),
      homeShelves: homeShelves ?? this.homeShelves,
      homeContinuation: clearHomeContinuation
          ? null
          : (homeContinuation ?? this.homeContinuation),
      homeLoadingMore: homeLoadingMore ?? this.homeLoadingMore,
      exploreLoading: exploreLoading ?? this.exploreLoading,
      exploreFeed: exploreFeed ?? this.exploreFeed,
      libraryLoading: libraryLoading ?? this.libraryLoading,
      playlists: playlists ?? this.playlists,
      albums: albums ?? this.albums,
      artists: artists ?? this.artists,
      likedSongs: likedSongs ?? this.likedSongs,
      ytHistory: ytHistory ?? this.ytHistory,
      downloadedTracks: downloadedTracks ?? this.downloadedTracks,
      localTracks: localTracks ?? this.localTracks,
      activeDownloads: activeDownloads ?? this.activeDownloads,
      searchHistory: searchHistory ?? this.searchHistory,
    );
  }
}

class MusicLibraryNotifier extends Notifier<MusicLibraryState> {
  static const _storage = FlutterSecureStorage();
  static const _downloadsMetaKey = 'music_downloads_meta_v1';
  static const _searchHistoryKey = 'music_search_history_v1';
  DateTime? _lastHomeMoreErrorAt;

  @override
  MusicLibraryState build() {
    Future.microtask(_bootstrap);
    return const MusicLibraryState();
  }

  Future<void> _bootstrap() async {
    final restored = await YtMusicAuthService.loadSessions();
    final innertube = ref.read(innertubeClientProvider);
    MusicAccountSession? active;
    if (restored.sessions.isNotEmpty) {
      active = restored.sessions.firstWhere(
        (s) => s.id == restored.activeId,
        orElse: () => restored.sessions.first,
      );
      innertube.configureSession(active);
    }

    List<String> searchHistory = const [];
    try {
      final rawSearch = await _storage.read(key: _searchHistoryKey);
      if (rawSearch != null && rawSearch.isNotEmpty) {
        searchHistory = (jsonDecode(rawSearch) as List).map((e) => '$e').toList();
      }
    } catch (_) {}

    state = state.copyWith(
      accounts: restored.sessions,
      activeAccountId: active?.id,
      searchHistory: searchHistory,
    );

    unawaited(loadHome());
    unawaited(loadExplore());
    unawaited(scanDownloads());
    if (active != null) {
      unawaited(refreshAccountProfile());
      unawaited(loadLibrary());
    }
  }

  Future<void> completeYtMusicLogin({
    required String cookie,
    String? pageId,
    String? dataSyncId,
    String? authUser,
    String? visitorData,
    String? clientVersion,
  }) async {
    final tempSession = MusicAccountSession(
      id: 'yt_${DateTime.now().millisecondsSinceEpoch}',
      cookie: cookie,
      pageId: pageId,
      dataSyncId: dataSyncId ?? pageId,
      authUser: authUser ?? '0',
      visitorData: visitorData,
      clientVersion: clientVersion,
    );

    final innertube = ref.read(innertubeClientProvider);
    innertube.configureSession(tempSession);
    final info = await innertube.fetchAccountInfo();

    final completeSession = tempSession.copyWith(
      name: info.name ?? 'YouTube Music',
      email: info.handle,
      avatarUrl: info.avatarUrl,
      channels: info.channels,
    );

    final nextAccounts = List<MusicAccountSession>.from(state.accounts);
    final existingIdx = completeSession.email != null
        ? nextAccounts.indexWhere((a) => a.email == completeSession.email)
        : -1;
    if (existingIdx >= 0) {
      nextAccounts[existingIdx] = completeSession;
    } else {
      nextAccounts.insert(0, completeSession);
    }

    state = state.copyWith(
      accounts: nextAccounts,
      activeAccountId: completeSession.id,
    );
    await YtMusicAuthService.saveSessions(nextAccounts, completeSession.id);

    unawaited(loadHome());
    unawaited(loadLibrary());
  }

  Future<void> refreshAccountProfile() async {
    final active = state.activeAccount;
    if (active == null) return;
    try {
      final info = await ref.read(innertubeClientProvider).fetchAccountInfo();
      final updated = active.copyWith(
        name: info.name ?? active.name,
        email: info.handle ?? active.email,
        avatarUrl: info.avatarUrl ?? active.avatarUrl,
        channels: info.channels.isNotEmpty ? info.channels : active.channels,
      );
      final list = state.accounts
          .map((a) => a.id == updated.id ? updated : a)
          .toList();
      state = state.copyWith(accounts: list);
      await YtMusicAuthService.saveSessions(list, state.activeAccountId);
    } catch (_) {}
  }

  Future<void> selectBrandChannel(YouTubeProfile profile) async {
    final active = state.activeAccount;
    if (active == null) return;
    final updatedChannels = active.channels
        .map((c) => YouTubeProfile(
              name: c.name,
              handle: c.handle,
              avatarUrl: c.avatarUrl,
              pageId: c.pageId,
              dataSyncId: c.dataSyncId,
              authUser: c.authUser,
              isBrandAccount: c.isBrandAccount,
              isSelected: c.id == profile.id,
            ))
        .toList();
    final updated = active.copyWith(
      name: profile.name,
      avatarUrl: profile.avatarUrl ?? active.avatarUrl,
      pageId: profile.pageId,
      dataSyncId: profile.dataSyncId ?? profile.pageId,
      authUser: profile.authUser ?? active.authUser,
      channels: updatedChannels,
    );
    final list = state.accounts
        .map((a) => a.id == updated.id ? updated : a)
        .toList();
    state = state.copyWith(accounts: list);
    ref.read(innertubeClientProvider).configureSession(updated);
    await YtMusicAuthService.saveSessions(list, state.activeAccountId);
    unawaited(loadHome());
    unawaited(loadLibrary());
  }

  Future<void> switchAccount(String id) async {
    final target = state.accounts.where((a) => a.id == id).firstOrNull;
    if (target == null) return;
    state = state.copyWith(activeAccountId: target.id);
    ref.read(innertubeClientProvider).configureSession(target);
    await YtMusicAuthService.saveSessions(state.accounts, target.id);
    unawaited(loadHome());
    unawaited(loadLibrary());
  }

  Future<void> signOutYtMusic(String id) async {
    final remaining = state.accounts.where((a) => a.id != id).toList();
    final nextActive = remaining.isNotEmpty ? remaining.first : null;
    ref.read(innertubeClientProvider).configureSession(nextActive);
    state = state.copyWith(
      accounts: remaining,
      activeAccountId: nextActive?.id,
      clearActiveAccount: nextActive == null,
      playlists: nextActive == null ? const [] : null,
      albums: nextActive == null ? const [] : null,
      artists: nextActive == null ? const [] : null,
      likedSongs: nextActive == null ? const [] : null,
      ytHistory: nextActive == null ? const [] : null,
    );
    if (remaining.isEmpty) {
      await YtMusicAuthService.clearAll();
    } else {
      await YtMusicAuthService.saveSessions(remaining, nextActive?.id);
    }
    unawaited(loadHome());
    if (nextActive != null) unawaited(loadLibrary());
  }

  Future<void> loadHome({String? chipParams}) async {
    state = state.copyWith(
      homeLoading: true,
      clearHomeError: true,
      selectedChipParams: chipParams,
      clearSelectedChip: chipParams == null,
    );
    try {
      _lastHomeMoreErrorAt = null;
      final feed = await ref
          .read(innertubeClientProvider)
          .fetchHome(chipParams: chipParams);
      state = state.copyWith(
        homeLoading: false,
        homeLoadingMore: false,
        chips: feed.chips.isNotEmpty ? feed.chips : state.chips,
        homeShelves: feed.shelves,
        homeContinuation: feed.continuation,
        clearHomeContinuation: feed.continuation == null,
      );
    } catch (e) {
      state = state.copyWith(
        homeLoading: false,
        homeLoadingMore: false,
        homeError: e.toString(),
      );
    }
  }

  Future<void> loadMoreHome() async {
    final token = state.homeContinuation;
    if (token == null ||
        token.isEmpty ||
        state.homeLoading ||
        state.homeLoadingMore) {
      return;
    }
    final lastErr = _lastHomeMoreErrorAt;
    if (lastErr != null &&
        DateTime.now().difference(lastErr) < const Duration(seconds: 5)) {
      return;
    }
    state = state.copyWith(homeLoadingMore: true);
    try {
      final next = await ref
          .read(innertubeClientProvider)
          .fetchHomeContinuation(token);
      _lastHomeMoreErrorAt = null;
      final noMore =
          next.continuation == null ||
          next.continuation!.isEmpty ||
          next.shelves.isEmpty;
      state = state.copyWith(
        homeLoadingMore: false,
        homeShelves: [...state.homeShelves, ...next.shelves],
        homeContinuation: noMore ? null : next.continuation,
        clearHomeContinuation: noMore,
      );
    } catch (_) {
      _lastHomeMoreErrorAt = DateTime.now();
      state = state.copyWith(homeLoadingMore: false);
    }
  }

  Future<void> loadExplore() async {
    state = state.copyWith(exploreLoading: true);
    try {
      final yt = ref.read(innertubeClientProvider);
      final feed = await yt.fetchExplore();
      state = state.copyWith(exploreLoading: false, exploreFeed: feed);
      unawaited(_hydrateExploreMoodThumbnails(yt, feed.moodsAndGenres));
    } catch (_) {
      state = state.copyWith(exploreLoading: false);
    }
  }

  Future<void> _hydrateExploreMoodThumbnails(
    InnertubeClient yt,
    List<MoodGenreTile> initialTiles,
  ) async {
    if (initialTiles.isEmpty) return;
    final list = List<MoodGenreTile>.from(initialTiles);
    const batchSize = 4;
    for (var i = 0; i < list.length && i < 36; i += batchSize) {
      final end = (i + batchSize).clamp(0, list.length);
      var changed = false;
      await Future.wait(
        List.generate(end - i, (offset) async {
          final idx = i + offset;
          final tile = list[idx];
          if (tile.thumbnailUrl != null && tile.thumbnailUrl!.isNotEmpty) {
            return;
          }
          final url = await yt.fetchMoodGenreThumbnail(
            tile.browseId,
            params: tile.params,
          );
          if (url != null && url.isNotEmpty) {
            list[idx] = tile.copyWith(thumbnailUrl: url);
            changed = true;
          }
        }),
      );
      if (changed) {
        state = state.copyWith(
          exploreFeed: state.exploreFeed.copyWith(moodsAndGenres: List.of(list)),
        );
      }
    }
  }

  Future<void> loadLibrary() async {
    final yt = ref.read(innertubeClientProvider);
    if (!yt.isSignedIn) return;
    state = state.copyWith(libraryLoading: true);
    try {
      final results = await Future.wait([
        yt.fetchLibrarySection('FEmusic_liked_playlists').catchError((_) => const <MusicShelfItem>[]),
        yt.fetchLibrarySection('FEmusic_liked_albums').catchError((_) => const <MusicShelfItem>[]),
        yt.fetchLibrarySection('FEmusic_library_corpus_track_artists').catchError((_) => const <MusicShelfItem>[]),
        yt.fetchLikedSongs().catchError((_) => const <MusicTrack>[]),
        yt.fetchYtHistory().catchError((_) => const <MusicTrack>[]),
      ]);
      state = state.copyWith(
        libraryLoading: false,
        playlists: results[0] as List<MusicShelfItem>,
        albums: results[1] as List<MusicShelfItem>,
        artists: results[2] as List<MusicShelfItem>,
        likedSongs: results[3] as List<MusicTrack>,
        ytHistory: results[4] as List<MusicTrack>,
      );
    } catch (_) {
      state = state.copyWith(libraryLoading: false);
    }
  }

  Future<void> scanDownloads() async {
    try {
      final raw = await _storage.read(key: _downloadsMetaKey);
      if (raw == null || raw.isEmpty) {
        state = state.copyWith(downloadedTracks: const []);
        return;
      }
      final list = (jsonDecode(raw) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(MusicTrack.fromJson)
          .toList();
      final verified = <MusicTrack>[];
      for (final t in list) {
        final file = await MusicStreamResolver.findDownloadedFile(t.id);
        if (file != null) {
          verified.add(t.copyWith(localPath: file.path));
        }
      }
      state = state.copyWith(downloadedTracks: verified);
    } catch (_) {}
  }

  Future<void> scanLocalAudio({bool requestPermission = true}) async {
    if (requestPermission) {
      var audioStatus = await Permission.audio.status;
      if (!audioStatus.isGranted) {
        audioStatus = await Permission.audio.request();
      }
      if (!audioStatus.isGranted) {
        var storageStatus = await Permission.storage.status;
        if (!storageStatus.isGranted) {
          await Permission.storage.request();
        }
      }
    }
    final scanned = await YtMusicAuthService.scanLocalAudio();
    state = state.copyWith(
      localTracks: scanned.map((s) => s.toTrack()).toList(),
    );
  }

  Future<void> downloadTrack(MusicTrack track) async {
    if (track.isLocal || track.id.isEmpty) return;
    final currentMap = Map<String, DownloadTaskState>.from(state.activeDownloads);
    currentMap[track.id] = DownloadTaskState(track: track, progress: 0.02);
    state = state.copyWith(activeDownloads: currentMap);

    try {
      final yt = ref.read(innertubeClientProvider);
      final file = await ref.read(streamResolverProvider).downloadTrack(
        track,
        cookie: yt.currentCookie,
        authUser: yt.currentAuthUser,
        visitorData: yt.currentVisitorData,
        onProgress: (p) {
          final m = Map<String, DownloadTaskState>.from(state.activeDownloads);
          m[track.id] = DownloadTaskState(track: track, progress: p);
          state = state.copyWith(activeDownloads: m);
        },
      );

      final savedTrack = track.copyWith(localPath: file.path);
      final updatedDownloads = [
        savedTrack,
        ...state.downloadedTracks.where((t) => t.id != savedTrack.id),
      ];
      final m = Map<String, DownloadTaskState>.from(state.activeDownloads);
      m[track.id] = DownloadTaskState(
        track: savedTrack,
        progress: 1.0,
        isComplete: true,
        filePath: file.path,
      );
      state = state.copyWith(
        downloadedTracks: updatedDownloads,
        activeDownloads: m,
      );
      await _storage.write(
        key: _downloadsMetaKey,
        value: jsonEncode(updatedDownloads.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      final m = Map<String, DownloadTaskState>.from(state.activeDownloads);
      m[track.id] = DownloadTaskState(track: track, error: e.toString());
      state = state.copyWith(activeDownloads: m);
    }
  }

  Future<void> deleteDownload(String videoId) async {
    try {
      final f = await MusicStreamResolver.findDownloadedFile(videoId);
      if (f != null && await f.exists()) {
        await f.delete();
      }
      final updated =
          state.downloadedTracks.where((t) => t.id != videoId).toList();
      final dlMap = Map<String, DownloadTaskState>.from(state.activeDownloads)
        ..remove(videoId);
      state = state.copyWith(downloadedTracks: updated, activeDownloads: dlMap);
      await _storage.write(
        key: _downloadsMetaKey,
        value: jsonEncode(updated.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> addSearchHistory(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final list = [clean, ...state.searchHistory.where((q) => q != clean)];
    if (list.length > 25) list.removeRange(25, list.length);
    state = state.copyWith(searchHistory: list);
    try {
      await _storage.write(key: _searchHistoryKey, value: jsonEncode(list));
    } catch (_) {}
  }

  Future<void> clearSearchHistory() async {
    state = state.copyWith(searchHistory: const []);
    try {
      await _storage.delete(key: _searchHistoryKey);
    } catch (_) {}
  }

  Future<void> createPlaylist(String title, {List<String> videoIds = const []}) async {
    await ref
        .read(innertubeClientProvider)
        .createPlaylist(title, videoIds: videoIds);
    await loadLibrary();
  }

  Future<void> addTrackToPlaylist(String playlistId, MusicTrack track) async {
    await ref
        .read(innertubeClientProvider)
        .addToPlaylist(playlistId, [track.id]);
    unawaited(loadLibrary());
  }

  Future<void> deletePlaylist(String playlistId) async {
    await ref.read(innertubeClientProvider).deletePlaylist(playlistId);
    await loadLibrary();
  }

  Future<void> resetForLogout() async {
    await YtMusicAuthService.clearAll();
    ref.read(innertubeClientProvider).configureSession(null);
    try {
      final dir = await MusicStreamResolver.downloadsDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
    state = const MusicLibraryState();
  }
}

final musicLibraryProvider =
    NotifierProvider<MusicLibraryNotifier, MusicLibraryState>(
        MusicLibraryNotifier.new);
