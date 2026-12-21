import 'dart:async';
import 'dart:convert';
import 'dart:io' show NetworkInterface;
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/services/addon_client.dart';
import 'package:rexon_home/src/features/music/services/innertube_client.dart';
import 'package:rexon_home/src/features/music/services/lyrics_service.dart';
import 'package:rexon_home/src/features/music/services/music_audio_handler.dart';
import 'package:rexon_home/src/features/music/services/stream_resolver.dart';

final addonClientProvider = Provider<AddonClient>((ref) => AddonClient());

final innertubeClientProvider = Provider<InnertubeClient>((ref) => InnertubeClient());

final streamResolverProvider = Provider<MusicStreamResolver>((ref) {
  final resolver = MusicStreamResolver();
  ref.onDispose(resolver.dispose);
  return resolver;
});

final musicLyricsServiceProvider = Provider<MusicLyricsService>(
  (ref) => MusicLyricsService(innertube: ref.read(innertubeClientProvider)),
);

class MusicPlayerState {
  final List<MusicTrack> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration bufferedPosition;
  final Duration duration;
  final bool shuffleEnabled;
  final MusicRepeatMode repeatMode;
  final StreamResolutionInfo? streamInfo;
  final LyricsResult? lyrics;
  final bool lyricsLoading;
  final Map<MusicLyricsSource, LyricsProviderStatus> lyricsProviderStates;
  final DateTime? sleepTimerEndsAt;
  final bool sleepAfterCurrentTrack;
  final String? error;
  final MusicSettings settings;
  final List<int> eqBandFrequenciesHz;
  final double eqMinDb;
  final double eqMaxDb;
  final double deviceVolume;
  final String outputDeviceName;
  final bool outputIsExternal;
  final bool loadingLossless;
  final List<PlayHistoryEntry> history;
  final Set<String> likedTrackIds;

  const MusicPlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.bufferedPosition = Duration.zero,
    this.duration = Duration.zero,
    this.shuffleEnabled = false,
    this.repeatMode = MusicRepeatMode.off,
    this.streamInfo,
    this.lyrics,
    this.lyricsLoading = false,
    this.lyricsProviderStates = const {},
    this.sleepTimerEndsAt,
    this.sleepAfterCurrentTrack = false,
    this.error,
    this.settings = const MusicSettings(),
    this.eqBandFrequenciesHz = const [60, 230, 910, 3600, 14000],
    this.eqMinDb = -12,
    this.eqMaxDb = 12,
    this.deviceVolume = 0.7,
    this.outputDeviceName = 'Phone',
    this.outputIsExternal = false,
    this.loadingLossless = false,
    this.history = const [],
    this.likedTrackIds = const {},
  });

  MusicTrack? get currentTrack =>
      currentIndex >= 0 && currentIndex < queue.length ? queue[currentIndex] : null;

  bool get hasTrack => currentTrack != null;

  bool isLiked(String id) => likedTrackIds.contains(id);

  MusicPlayerState copyWith({
    List<MusicTrack>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? bufferedPosition,
    Duration? duration,
    bool? shuffleEnabled,
    MusicRepeatMode? repeatMode,
    StreamResolutionInfo? streamInfo,
    bool clearStreamInfo = false,
    LyricsResult? lyrics,
    bool clearLyrics = false,
    bool? lyricsLoading,
    Map<MusicLyricsSource, LyricsProviderStatus>? lyricsProviderStates,
    DateTime? sleepTimerEndsAt,
    bool clearSleepTimer = false,
    bool? sleepAfterCurrentTrack,
    String? error,
    bool clearError = false,
    MusicSettings? settings,
    List<int>? eqBandFrequenciesHz,
    double? eqMinDb,
    double? eqMaxDb,
    double? deviceVolume,
    String? outputDeviceName,
    bool? outputIsExternal,
    bool? loadingLossless,
    List<PlayHistoryEntry>? history,
    Set<String>? likedTrackIds,
  }) {
    return MusicPlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      duration: duration ?? this.duration,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
      streamInfo: clearStreamInfo ? null : (streamInfo ?? this.streamInfo),
      lyrics: clearLyrics ? null : (lyrics ?? this.lyrics),
      lyricsLoading: lyricsLoading ?? this.lyricsLoading,
      lyricsProviderStates: lyricsProviderStates ?? this.lyricsProviderStates,
      sleepTimerEndsAt:
          clearSleepTimer ? null : (sleepTimerEndsAt ?? this.sleepTimerEndsAt),
      sleepAfterCurrentTrack:
          sleepAfterCurrentTrack ?? this.sleepAfterCurrentTrack,
      error: clearError ? null : (error ?? this.error),
      settings: settings ?? this.settings,
      eqBandFrequenciesHz: eqBandFrequenciesHz ?? this.eqBandFrequenciesHz,
      eqMinDb: eqMinDb ?? this.eqMinDb,
      eqMaxDb: eqMaxDb ?? this.eqMaxDb,
      deviceVolume: deviceVolume ?? this.deviceVolume,
      outputDeviceName: outputDeviceName ?? this.outputDeviceName,
      outputIsExternal: outputIsExternal ?? this.outputIsExternal,
      loadingLossless: loadingLossless ?? this.loadingLossless,
      history: history ?? this.history,
      likedTrackIds: likedTrackIds ?? this.likedTrackIds,
    );
  }
}

class MusicController extends Notifier<MusicPlayerState> {
  static const _storage = FlutterSecureStorage();
  static const _musicChannel = MethodChannel('rexon_home/music');
  static const _settingsKey = 'music_player_settings_v1';
  static const _historyKey = 'music_play_history_v1';
  static const _likesKey = 'music_liked_ids_v1';

  RexonMusicAudioHandler? _handler;
  Future<RexonMusicAudioHandler>? _handlerFuture;
  final List<StreamSubscription<dynamic>> _subs = [];
  Timer? _sleepTimer;
  final _rng = Random();
  int _playEpoch = 0;
  int _midPlayRecoveryCount = 0;
  bool _isLoadingTrack = false;
  bool _eqSynced = false;

  @override
  MusicPlayerState build() {
    ref.onDispose(() {
      _sleepTimer?.cancel();
      for (final s in _subs) {
        s.cancel();
      }
      _subs.clear();
    });
    Future.microtask(_restorePersisted);
    return const MusicPlayerState();
  }

  Future<void> _restorePersisted() async {
    try {
      final rawSettings = await _storage.read(key: _settingsKey);
      final rawHistory = await _storage.read(key: _historyKey);
      final rawLikes = await _storage.read(key: _likesKey);
      var settings = state.settings;
      if (rawSettings != null && rawSettings.isNotEmpty) {
        settings = MusicSettings.fromJsonString(rawSettings);
      }
      var history = <PlayHistoryEntry>[];
      if (rawHistory != null && rawHistory.isNotEmpty) {
        history = (jsonDecode(rawHistory) as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(PlayHistoryEntry.fromJson)
            .toList();
      }
      var likes = <String>{};
      if (rawLikes != null && rawLikes.isNotEmpty) {
        likes = (jsonDecode(rawLikes) as List<dynamic>).map((e) => '$e').toSet();
      }
      state = state.copyWith(
        settings: settings,
        history: history,
        likedTrackIds: likes,
      );
      unawaited(refreshAudioDeviceInfo());
    } catch (_) {}
  }

  Future<void> refreshAudioDeviceInfo() async {
    try {
      final res = await _musicChannel
          .invokeMapMethod<String, dynamic>('getAudioOutputInfo');
      if (res != null) {
        state = state.copyWith(
          deviceVolume: (res['volume'] as num?)?.toDouble() ?? state.deviceVolume,
          outputDeviceName:
              (res['deviceName'] as String?) ?? state.outputDeviceName,
          outputIsExternal: (res['isExternal'] as bool?) ?? false,
        );
      }
    } catch (_) {}
  }

  Future<void> setDeviceVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(deviceVolume: clamped);
    try {
      await _musicChannel.invokeMethod<dynamic>(
        'setMediaVolume',
        {'volume': clamped},
      );
    } catch (_) {}
    try {
      await _handler?.player.setVolume(1.0);
    } catch (_) {}
  }

  Future<void> openAudioOutputPicker() async {
    try {
      await _musicChannel.invokeMethod<dynamic>('openMediaOutputPicker');
    } catch (_) {}
  }

  Future<RexonMusicAudioHandler> _ensureHandler() {
    if (_handler != null) return Future.value(_handler!);
    return _handlerFuture ??= _initHandler().catchError((Object e) {
      _handlerFuture = null;
      throw e;
    });
  }

  Future<RexonMusicAudioHandler> _initHandler() async {
    final h = await RexonMusicAudioHandler.ensureInitialized();
    _handler = h;
    h.onNextRequested = skipNext;
    h.onPrevRequested = skipPrevious;
    h.onTrackCompleted = _handleTrackCompleted;

    _subs.add(h.player.playingStream.listen((playing) {
      state = state.copyWith(isPlaying: playing);
    }));
    _subs.add(h.player.positionStream.listen((pos) {
      state = state.copyWith(position: pos);
    }));
    _subs.add(h.player.bufferedPositionStream.listen((buf) {
      state = state.copyWith(bufferedPosition: buf);
    }));
    _subs.add(h.player.durationStream.listen((dur) {
      if (dur != null) state = state.copyWith(duration: dur);
    }));
    _subs.add(h.player.processingStateStream.listen((proc) {
      final buffering = proc == ProcessingState.loading ||
          proc == ProcessingState.buffering ||
          (_isLoadingTrack && proc == ProcessingState.idle);
      state = state.copyWith(isBuffering: buffering);
    }));
    _subs.add(h.player.errorStream.listen((err) {
      if (_isLoadingTrack) return;
      if (state.currentTrack != null && _midPlayRecoveryCount < 3) {
        final attempt = ++_midPlayRecoveryCount;
        unawaited(_recoverFromMidPlaybackError(attempt: attempt));
      } else {
        state = state.copyWith(
          isPlaying: false,
          isBuffering: false,
          error: 'Playback interrupted: ${err.message ?? err.code}',
        );
      }
    }));

    return h;
  }

  Future<void> _syncEqualizerAfterLoad(RexonMusicAudioHandler h) async {
    if (_eqSynced) return;
    final eqInfo = await h.readEqualizerInfo();
    if (!eqInfo.supported) return;
    _eqSynced = true;
    final adjustedBands =
        List<double>.generate(eqInfo.centerFreqsHz.length, (i) {
      return i < state.settings.eqBandsDb.length
          ? state.settings.eqBandsDb[i]
          : 0.0;
    });
    final updatedSettings = state.settings.copyWith(eqBandsDb: adjustedBands);
    state = state.copyWith(
      eqBandFrequenciesHz: eqInfo.centerFreqsHz,
      eqMinDb: eqInfo.minDb,
      eqMaxDb: eqInfo.maxDb,
      settings: updatedSettings,
    );
    await h.applyEqualizer(updatedSettings.eqEnabled, updatedSettings.eqBandsDb);
  }

  Future<MusicAudioQuality> _effectiveAudioQuality() async {
    final wifiQ = state.settings.wifiQuality;
    final cellQ = state.settings.cellularQuality;
    if (wifiQ == cellQ) return wifiQ;
    try {
      final ifaces = await NetworkInterface.list(includeLoopback: false);
      final onWifiOrEth = ifaces.any((i) {
        final n = i.name.toLowerCase();
        return (n.startsWith('wlan') || n.startsWith('eth') || n.startsWith('en')) &&
            i.addresses.isNotEmpty;
      });
      if (onWifiOrEth) return wifiQ;
      final onCell = ifaces.any((i) {
        final n = i.name.toLowerCase();
        return (n.startsWith('rmnet') || n.startsWith('ccmni') || n.startsWith('pdp')) &&
            i.addresses.isNotEmpty;
      });
      if (onCell) return cellQ;
    } catch (_) {}
    return wifiQ;
  }

  Future<void> playTrack(
    MusicTrack track, {
    List<MusicTrack>? queue,
    int? index,
    bool loadAutoplayIfSingle = true,
  }) async {
    List<MusicTrack> nextQueue;
    int nextIndex;
    if (queue != null && queue.isNotEmpty) {
      nextQueue = queue;
      nextIndex = index ??
          queue.indexWhere((t) => t.id == track.id).clamp(0, queue.length - 1);
    } else {
      nextQueue = [track.copyWith(queueTier: QueueTier.context)];
      nextIndex = 0;
    }

    state = state.copyWith(
      queue: nextQueue,
      currentIndex: nextIndex,
      position: Duration.zero,
      duration: Duration(seconds: track.durationSeconds),
      clearError: true,
    );

    await _startIndex(nextIndex);

    if (loadAutoplayIfSingle &&
        (queue == null || queue.length <= 1) &&
        !track.isLocal) {
      unawaited(_appendRadioTracks(track));
    }
  }

  Future<void> startRadio(MusicTrack seed) async {
    await playTrack(seed, loadAutoplayIfSingle: true);
  }

  Future<void> playNext(MusicTrack track) async {
    if (state.queue.isEmpty) {
      await playTrack(track);
      return;
    }
    final nextQueue = insertIntoTieredQueue(
      queue: state.queue,
      currentIndex: state.currentIndex,
      track: track,
      playNext: true,
    );
    state = state.copyWith(queue: nextQueue);
  }

  Future<void> addToQueue(MusicTrack track) async {
    if (state.queue.isEmpty) {
      await playTrack(track);
      return;
    }
    final nextQueue = insertIntoTieredQueue(
      queue: state.queue,
      currentIndex: state.currentIndex,
      track: track,
      playNext: false,
    );
    state = state.copyWith(queue: nextQueue);
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length || state.queue.length <= 1) {
      return;
    }
    final list = List<MusicTrack>.from(state.queue)..removeAt(index);
    var cur = state.currentIndex;
    if (index < cur) {
      cur--;
    } else if (index == cur) {
      cur = cur.clamp(0, list.length - 1);
      state = state.copyWith(queue: list, currentIndex: cur);
      unawaited(_startIndex(cur));
      return;
    }
    state = state.copyWith(queue: list, currentIndex: cur);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= state.queue.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    final list = List<MusicTrack>.from(state.queue);
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), moved);

    var cur = state.currentIndex;
    if (cur == oldIndex) {
      cur = newIndex;
    } else if (oldIndex < cur && newIndex >= cur) {
      cur--;
    } else if (oldIndex > cur && newIndex <= cur) {
      cur++;
    }
    state = state.copyWith(queue: list, currentIndex: cur);
  }

  Future<void> jumpToQueueIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    state = state.copyWith(currentIndex: index, position: Duration.zero);
    await _startIndex(index);
  }

  Future<void> _appendRadioTracks(MusicTrack seed) async {
    try {
      final res = await ref.read(innertubeClientProvider).next(videoId: seed.id);
      if (res.tracks.isEmpty) return;
      final curId = state.currentTrack?.id;
      if (curId != seed.id) return;
      final existingIds = state.queue.map((t) => t.id).toSet();
      final additions = res.tracks
          .where((t) => !existingIds.contains(t.id))
          .map((t) => t.copyWith(queueTier: QueueTier.autoplay))
          .toList();
      if (additions.isNotEmpty) {
        state = state.copyWith(queue: [...state.queue, ...additions]);
      }
    } catch (_) {}
  }

  Future<void> _recoverFromMidPlaybackError({int attempt = 1}) async {
    final track = state.currentTrack;
    final resumePos = state.position;
    final failedClient = state.streamInfo?.clientName;
    if (track == null || _isLoadingTrack) return;
    final epoch = ++_playEpoch;
    _isLoadingTrack = true;
    state = state.copyWith(isBuffering: true, clearError: true);
    try {
      final h = await _ensureHandler();
      final quality = await _effectiveAudioQuality();
      final yt = ref.read(innertubeClientProvider);
      final resolver = ref.read(streamResolverProvider);
      resolver.invalidateTrack(track.id);
      final stream = await resolver.resolve(
        track,
        quality: quality,
        jiosaavnEnabled: state.settings.jiosaavnEnabled,
        addons: state.settings.addons,
        cookie: yt.currentCookie,
        authUser: yt.currentAuthUser,
        visitorData: yt.currentVisitorData,
        excludeClients: attempt > 1 ? {?failedClient} : const {},
        preferOpus: attempt == 1 && !(state.streamInfo?.mimeType.contains('webm') ?? false),
      );
      if (epoch != _playEpoch) return;
      final useDirect = stream.isOffline || stream.sourceKind != MusicStreamSourceKind.youtube;
      final proxyUrl = useDirect ? null : await resolver.toPlayableProxyUrl(stream);
      await h.loadAndPlay(
        track: track,
        stream: stream,
        playbackUrlOverride: proxyUrl,
        speed: state.settings.playbackSpeed,
        skipSilence: state.settings.skipSilence,
        fadeIn: false,
        normalizeAudio: state.settings.normalizeAudio,
      );
      if (resumePos > const Duration(seconds: 2)) {
        await h.seek(resumePos);
      }
      if (epoch != _playEpoch) return;
      state = state.copyWith(
        streamInfo: stream,
        isBuffering: false,
        isPlaying: true,
        clearError: true,
      );
    } catch (e) {
      if (epoch != _playEpoch) return;
      state = state.copyWith(
        isBuffering: false,
        isPlaying: false,
        error: 'Playback error: $e',
      );
    } finally {
      if (epoch == _playEpoch) {
        _isLoadingTrack = false;
      }
    }
  }

  void _prefetchNextTrack(int currentIndex) {
    final nextIdx = currentIndex + 1;
    if (nextIdx >= state.queue.length) return;
    final nextTrack = state.queue[nextIdx];
    final yt = ref.read(innertubeClientProvider);
    unawaited(() async {
      final quality = await _effectiveAudioQuality();
      await ref.read(streamResolverProvider).prefetch(
            nextTrack,
            quality: quality,
            jiosaavnEnabled: state.settings.jiosaavnEnabled,
            addons: state.settings.addons,
            cookie: yt.currentCookie,
            authUser: yt.currentAuthUser,
            visitorData: yt.currentVisitorData,
          );
    }());
  }

  Future<void> _startIndex(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    final epoch = ++_playEpoch;
    _isLoadingTrack = true;
    _midPlayRecoveryCount = 0;
    final track = state.queue[index];

    final expectLossless = state.settings.wifiQuality == MusicAudioQuality.lossless &&
        state.settings.addons.any((a) => a.enabled);

    state = state.copyWith(
      currentIndex: index,
      isBuffering: true,
      loadingLossless: expectLossless,
      clearError: true,
      clearLyrics: true,
      clearStreamInfo: true,
      lyricsLoading: !track.isLocal,
    );

    unawaited(_loadLyricsFor(track, epoch));
    unawaited(refreshAudioDeviceInfo());

    try {
      final h = await _ensureHandler();
      final quality = await _effectiveAudioQuality();
      final yt = ref.read(innertubeClientProvider);
      final resolver = ref.read(streamResolverProvider);

      StreamResolutionInfo stream = await resolver.resolve(
        track,
        quality: quality,
        jiosaavnEnabled: state.settings.jiosaavnEnabled,
        addons: state.settings.addons,
        cookie: yt.currentCookie,
        authUser: yt.currentAuthUser,
        visitorData: yt.currentVisitorData,
      );
      if (epoch != _playEpoch) return;
      var useDirect = stream.isOffline || stream.sourceKind != MusicStreamSourceKind.youtube;
      var proxyUrl = useDirect ? null : await resolver.toPlayableProxyUrl(stream);

      try {
        await h.loadAndPlay(
          track: track,
          stream: stream,
          playbackUrlOverride: proxyUrl,
          speed: state.settings.playbackSpeed,
          skipSilence: state.settings.skipSilence,
          fadeIn: state.settings.crossfadeSeconds > 0,
          normalizeAudio: state.settings.normalizeAudio,
        );
      } catch (firstErr) {
        if (epoch != _playEpoch || stream.isOffline) rethrow;
        // Player rejected the first resolved URL — evict and try another client.
        resolver.invalidateTrack(track.id);
        stream = await resolver.resolve(
          track,
          quality: quality,
          jiosaavnEnabled: state.settings.jiosaavnEnabled,
          addons: state.settings.addons,
          cookie: yt.currentCookie,
          authUser: yt.currentAuthUser,
          visitorData: yt.currentVisitorData,
          excludeClients: {stream.clientName},
        );
        if (epoch != _playEpoch) return;
        useDirect = stream.isOffline || stream.sourceKind != MusicStreamSourceKind.youtube;
        proxyUrl = useDirect ? null : await resolver.toPlayableProxyUrl(stream);
        await h.loadAndPlay(
          track: track,
          stream: stream,
          playbackUrlOverride: proxyUrl,
          speed: state.settings.playbackSpeed,
          skipSilence: state.settings.skipSilence,
          fadeIn: state.settings.crossfadeSeconds > 0,
          normalizeAudio: state.settings.normalizeAudio,
        );
      }
      if (epoch != _playEpoch) return;

      state = state.copyWith(
        streamInfo: stream,
        isBuffering: false,
        loadingLossless: false,
        isPlaying: true,
      );
      unawaited(_syncEqualizerAfterLoad(h));
      _recordPlayHistory(track);
      _prefetchNextTrack(index);
    } catch (e) {
      if (epoch != _playEpoch) return;
      state = state.copyWith(
        isBuffering: false,
        loadingLossless: false,
        isPlaying: false,
        error: e.toString(),
      );
    } finally {
      if (epoch == _playEpoch) {
        _isLoadingTrack = false;
      }
    }
  }

  Future<void> _loadLyricsFor(MusicTrack track, int epoch) async {
    final svc = ref.read(musicLyricsServiceProvider);
    final ordered = MusicLyricsSource.ordered(state.settings.lyricsSourceOrder);
    final enabled = MusicLyricsSource.enabledSet(state.settings.enabledLyricsSources);
    final known = svc.knownStatesForTrack(track.id);
    if (epoch == _playEpoch) {
      state = state.copyWith(
        lyricsProviderStates: known,
        lyricsLoading: !track.isLocal,
      );
    }

    try {
      final res = await svc.fetchLyrics(
        track,
        order: ordered,
        enabledSources: enabled,
        prioritizeSyllableSync: state.settings.prioritizeSyllableSync,
        onSourceStarted: (src) {
          if (epoch != _playEpoch) return;
          final nextMap = Map<MusicLyricsSource, LyricsProviderStatus>.from(
            state.lyricsProviderStates,
          )..[src] = LyricsProviderStatus.fetching;
          state = state.copyWith(lyricsProviderStates: nextMap);
        },
        onSourceResult: (src, result) {
          if (epoch != _playEpoch) return;
          final nextMap = Map<MusicLyricsSource, LyricsProviderStatus>.from(
            state.lyricsProviderStates,
          )..[src] = result != null
              ? LyricsProviderStatus.found
              : LyricsProviderStatus.notFound;
          state = state.copyWith(lyricsProviderStates: nextMap);
        },
      );
      if (epoch != _playEpoch) return;
      state = state.copyWith(lyrics: res, lyricsLoading: false);
    } catch (_) {
      if (epoch != _playEpoch) return;
      state = state.copyWith(lyricsLoading: false);
    }
  }

  /// Switches the active track's lyrics to a specific provider selected by the user.
  Future<bool> selectLyricsProvider(MusicLyricsSource source) async {
    final track = state.currentTrack;
    if (track == null) return false;
    final epoch = _playEpoch;
    final svc = ref.read(musicLyricsServiceProvider);

    final cached = svc.cachedResultFor(track.id, source);
    if (cached != null) {
      state = state.copyWith(lyrics: cached, lyricsLoading: false);
      return true;
    }

    final fetchingMap = Map<MusicLyricsSource, LyricsProviderStatus>.from(
      state.lyricsProviderStates,
    )..[source] = LyricsProviderStatus.fetching;
    state = state.copyWith(lyricsProviderStates: fetchingMap);

    final fetched = await svc.fetchFromSource(track, source);
    if (epoch != _playEpoch) return false;

    final updatedMap = Map<MusicLyricsSource, LyricsProviderStatus>.from(
      state.lyricsProviderStates,
    )..[source] = fetched != null
        ? LyricsProviderStatus.found
        : LyricsProviderStatus.notFound;

    if (fetched != null) {
      state = state.copyWith(
        lyrics: fetched,
        lyricsLoading: false,
        lyricsProviderStates: updatedMap,
      );
      return true;
    }
    state = state.copyWith(lyricsProviderStates: updatedMap);
    return false;
  }

  void _recordPlayHistory(MusicTrack track) {
    if (!state.settings.saveHistory) return;
    final list = List<PlayHistoryEntry>.from(state.history);
    final existingIdx = list.indexWhere((e) => e.track.id == track.id);
    final prevCount = existingIdx >= 0 ? list[existingIdx].playCount : 0;
    if (existingIdx >= 0) list.removeAt(existingIdx);
    list.insert(
      0,
      PlayHistoryEntry(
        track: track,
        playedAtMs: DateTime.now().millisecondsSinceEpoch,
        playCount: prevCount + 1,
      ),
    );
    if (list.length > 150) {
      list.removeRange(150, list.length);
    }
    state = state.copyWith(history: list);
    unawaited(
      _storage.write(
        key: _historyKey,
        value: jsonEncode(list.map((e) => e.toJson()).toList()),
      ),
    );
  }

  Future<void> clearHistory() async {
    state = state.copyWith(history: const []);
    try {
      await _storage.delete(key: _historyKey);
    } catch (_) {}
  }

  void _handleTrackCompleted() {
    if (state.sleepAfterCurrentTrack) {
      state = state.copyWith(sleepAfterCurrentTrack: false, isPlaying: false);
      return;
    }
    if (state.repeatMode == MusicRepeatMode.one) {
      unawaited(() async {
        await seekTo(Duration.zero);
        await _handler?.play();
      }());
      return;
    }
    unawaited(skipNext(autoTriggered: true));
  }

  Future<void> togglePlayPause() async {
    final h = await _ensureHandler();
    if (state.isPlaying) {
      await h.pause();
    } else {
      final proc = h.player.processingState;
      if ((state.streamInfo == null ||
              state.error != null ||
              proc == ProcessingState.idle) &&
          state.currentTrack != null) {
        await _startIndex(state.currentIndex);
      } else if (proc == ProcessingState.completed) {
        await h.seek(Duration.zero);
        await h.play();
      } else {
        await h.play();
      }
    }
  }

  Future<void> skipNext({bool autoTriggered = false}) async {
    if (state.queue.isEmpty) return;
    if (state.shuffleEnabled && state.queue.length > 1) {
      var nextIdx = _rng.nextInt(state.queue.length);
      if (nextIdx == state.currentIndex) {
        nextIdx = (state.currentIndex + 1) % state.queue.length;
      }
      await _startIndex(nextIdx);
      return;
    }

    final nextIdx = state.currentIndex + 1;
    if (nextIdx < state.queue.length) {
      await _startIndex(nextIdx);
    } else if (state.repeatMode == MusicRepeatMode.all || !autoTriggered) {
      await _startIndex(0);
    } else {
      await _handler?.pause();
      await _handler?.seek(Duration.zero);
    }
  }

  Future<void> skipPrevious() async {
    if (state.queue.isEmpty) return;
    if (state.position.inSeconds > 4) {
      await seekTo(Duration.zero);
      return;
    }
    final prevIdx = state.currentIndex - 1;
    if (prevIdx >= 0) {
      await _startIndex(prevIdx);
    } else if (state.repeatMode == MusicRepeatMode.all) {
      await _startIndex(state.queue.length - 1);
    } else {
      await seekTo(Duration.zero);
    }
  }

  Future<void> seekTo(Duration pos) async {
    await _handler?.seek(pos);
    state = state.copyWith(position: pos);
  }

  void toggleShuffle() {
    state = state.copyWith(shuffleEnabled: !state.shuffleEnabled);
  }

  void cycleRepeat() {
    final next = switch (state.repeatMode) {
      MusicRepeatMode.off => MusicRepeatMode.all,
      MusicRepeatMode.all => MusicRepeatMode.one,
      MusicRepeatMode.one => MusicRepeatMode.off,
    };
    state = state.copyWith(repeatMode: next);
  }

  Future<void> toggleLike(MusicTrack track) async {
    final currentlyLiked = state.isLiked(track.id);
    final nextSet = Set<String>.from(state.likedTrackIds);
    final nextStatus = currentlyLiked
        ? MusicLikeStatus.indifferent
        : MusicLikeStatus.like;
    if (currentlyLiked) {
      nextSet.remove(track.id);
    } else {
      nextSet.add(track.id);
    }
    state = state.copyWith(likedTrackIds: nextSet);
    unawaited(_storage.write(key: _likesKey, value: jsonEncode(nextSet.toList())));

    final yt = ref.read(innertubeClientProvider);
    if (yt.isSignedIn && !track.isLocal) {
      unawaited(yt.rateTrack(track.id, nextStatus).catchError((_) {}));
    }
  }

  // ── Settings & Audio Effects ───────────────────────────────────────────────

  Future<void> _updateSettings(MusicSettings next) async {
    state = state.copyWith(settings: next);
    try {
      await _storage.write(key: _settingsKey, value: next.toJsonString());
    } catch (_) {}
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await _updateSettings(state.settings.copyWith(playbackSpeed: clamped));
    await _handler?.player.setSpeed(clamped);
  }

  Future<void> setSkipSilence(bool enabled) async {
    await _updateSettings(state.settings.copyWith(skipSilence: enabled));
    try {
      await _handler?.player.setSkipSilenceEnabled(enabled);
    } catch (_) {}
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    await _updateSettings(state.settings.copyWith(crossfadeSeconds: seconds.clamp(0, 12)));
  }

  Future<void> setNormalizeAudio(bool enabled) async {
    await _updateSettings(state.settings.copyWith(normalizeAudio: enabled));
  }

  Future<void> setWifiQuality(MusicAudioQuality quality) async {
    await _updateSettings(state.settings.copyWith(wifiQuality: quality));
    ref.read(streamResolverProvider).clearCache();
  }

  Future<void> setCellularQuality(MusicAudioQuality quality) async {
    await _updateSettings(state.settings.copyWith(cellularQuality: quality));
    ref.read(streamResolverProvider).clearCache();
  }

  Future<void> setWifiMaxKbps(int kbps) =>
      setWifiQuality(MusicAudioQuality.fromNameOrKbps(null, kbps));

  Future<void> setMobileMaxKbps(int kbps) =>
      setCellularQuality(MusicAudioQuality.fromNameOrKbps(null, kbps));

  Future<void> setJioSaavnEnabled(bool enabled) async {
    await _updateSettings(state.settings.copyWith(jiosaavnEnabled: enabled));
    ref.read(streamResolverProvider).clearCache();
  }

  Future<void> toggleAutoplay() async {
    final nextVal = !state.settings.autoplayEnabled;
    await _updateSettings(state.settings.copyWith(autoplayEnabled: nextVal));
    if (nextVal && state.currentTrack != null && state.queue.length <= state.currentIndex + 2) {
      unawaited(_appendRadioTracks(state.currentTrack!));
    }
  }

  Future<void> toggleAutomix() async {
    final nextVal = !state.settings.automixEnabled;
    await _updateSettings(
      state.settings.copyWith(
        automixEnabled: nextVal,
        crossfadeSeconds: nextVal
            ? (state.settings.crossfadeSeconds == 0 ? 4 : state.settings.crossfadeSeconds)
            : 0,
      ),
    );
  }

  Future<String?> addAddonByUrl(String rawUrl) async {
    final base = AddonClient.normalizeBaseUrl(rawUrl);
    if (base.isEmpty) return 'Enter a valid addon URL';
    try {
      final manifest = await ref.read(addonClientProvider).fetchManifest(base);
      final existing = List<MusicAddonConfig>.from(state.settings.addons);
      final idx = existing.indexWhere((a) => AddonClient.normalizeBaseUrl(a.url) == base);
      final config = MusicAddonConfig(
        id: idx >= 0 ? existing[idx].id : 'addon_${DateTime.now().millisecondsSinceEpoch}',
        url: base,
        label: manifest.name,
        enabled: true,
        supportsLossless: manifest.lossless,
      );
      if (idx >= 0) {
        existing[idx] = config;
      } else {
        existing.add(config);
      }
      await _updateSettings(state.settings.copyWith(addons: existing));
      ref.read(streamResolverProvider).clearCache();
      return null;
    } catch (e) {
      return 'Could not reach addon manifest: $e';
    }
  }

  Future<void> toggleAddon(String id) async {
    final updated = state.settings.addons
        .map((a) => a.id == id ? a.copyWith(enabled: !a.enabled) : a)
        .toList();
    await _updateSettings(state.settings.copyWith(addons: updated));
    ref.read(streamResolverProvider).clearCache();
  }

  Future<void> removeAddon(String id) async {
    final updated = state.settings.addons.where((a) => a.id != id).toList();
    await _updateSettings(state.settings.copyWith(addons: updated));
    ref.read(streamResolverProvider).clearCache();
  }

  Future<void> setLyricsSourceOrder(List<MusicLyricsSource> order) async {
    await _updateSettings(
      state.settings.copyWith(
        lyricsSourceOrder: order.map((s) => s.name).toList(),
      ),
    );
    _reloadCurrentTrackLyrics();
  }

  Future<void> toggleLyricsSource(MusicLyricsSource source) async {
    final current = MusicLyricsSource.enabledSet(state.settings.enabledLyricsSources);
    final next = Set<MusicLyricsSource>.from(current);
    if (next.contains(source)) {
      if (next.length <= 1) return;
      next.remove(source);
    } else {
      next.add(source);
    }
    await _updateSettings(
      state.settings.copyWith(
        enabledLyricsSources: next.map((s) => s.name).toSet(),
      ),
    );
    _reloadCurrentTrackLyrics();
  }

  Future<void> setPrioritizeSyllableSync(bool enabled) async {
    await _updateSettings(
      state.settings.copyWith(prioritizeSyllableSync: enabled),
    );
    _reloadCurrentTrackLyrics();
  }

  Future<void> resetLyricsSourceSettings() async {
    await _updateSettings(
      state.settings.copyWith(
        lyricsSourceOrder: MusicLyricsSource.defaultOrderIds,
        enabledLyricsSources: MusicLyricsSource.defaultEnabledIds,
        prioritizeSyllableSync: false,
      ),
    );
    _reloadCurrentTrackLyrics();
  }

  void _reloadCurrentTrackLyrics() {
    final track = state.currentTrack;
    if (track == null || track.isLocal) return;
    unawaited(_loadLyricsFor(track, _playEpoch));
  }

  Future<void> setEqualizerEnabled(bool enabled) async {
    final next = state.settings.copyWith(eqEnabled: enabled);
    await _updateSettings(next);
    await _handler?.applyEqualizer(enabled, next.eqBandsDb);
  }

  Future<void> selectEqualizerPreset(MusicEqualizerPreset preset) async {
    final sampled = preset.sampleForBandCount(state.eqBandFrequenciesHz.length);
    final next = state.settings.copyWith(
      eqEnabled: true,
      eqPresetName: preset.name,
      eqBandsDb: sampled,
    );
    await _updateSettings(next);
    await _handler?.applyEqualizer(true, sampled);
  }

  Future<void> setEqualizerBand(int index, double gainDb) async {
    final list = List<double>.from(state.settings.eqBandsDb);
    if (index < 0 || index >= list.length) return;
    list[index] = gainDb.clamp(state.eqMinDb, state.eqMaxDb);
    final next = state.settings.copyWith(
      eqEnabled: true,
      eqPresetName: 'Custom',
      eqBandsDb: list,
    );
    await _updateSettings(next);
    await _handler?.applyEqualizer(true, list);
  }

  void setSleepTimer(int? minutes, {bool afterCurrentTrack = false}) {
    _sleepTimer?.cancel();
    if (afterCurrentTrack) {
      state = state.copyWith(
        clearSleepTimer: true,
        sleepAfterCurrentTrack: true,
      );
      return;
    }
    if (minutes == null || minutes <= 0) {
      state = state.copyWith(clearSleepTimer: true, sleepAfterCurrentTrack: false);
      return;
    }
    final ends = DateTime.now().add(Duration(minutes: minutes));
    state = state.copyWith(
      sleepTimerEndsAt: ends,
      sleepAfterCurrentTrack: false,
    );
    _sleepTimer = Timer(Duration(minutes: minutes), () async {
      await _handler?.pause();
      state = state.copyWith(clearSleepTimer: true, isPlaying: false);
    });
  }

  Future<void> stopAndReset() async {
    _playEpoch++;
    _isLoadingTrack = false;
    _sleepTimer?.cancel();
    try {
      await _handler?.stop();
    } catch (_) {}
    ref.read(streamResolverProvider).clearCache();
    state = const MusicPlayerState();
  }
}

final musicPlayerProvider =
    NotifierProvider<MusicController, MusicPlayerState>(MusicController.new);
