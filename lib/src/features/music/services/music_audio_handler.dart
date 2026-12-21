import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';

class EqHardwareInfo {
  final bool supported;
  final double minDb;
  final double maxDb;
  final List<int> centerFreqsHz;

  const EqHardwareInfo({
    this.supported = false,
    this.minDb = -12,
    this.maxDb = 12,
    this.centerFreqsHz = const [60, 230, 910, 3600, 14000],
  });
}

class RexonMusicAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  static RexonMusicAudioHandler? _instance;
  static Future<RexonMusicAudioHandler>? _initFuture;

  static Future<RexonMusicAudioHandler> ensureInitialized() {
    if (_instance != null) return Future.value(_instance!);
    return _initFuture ??= _createHandler().catchError((Object e) {
      _initFuture = null;
      throw e;
    });
  }

  static Future<RexonMusicAudioHandler> _createHandler() async {
    try {
      final handler = await AudioService.init(
        builder: () => RexonMusicAudioHandler._internal(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'in.rexonspace.rexon_home.channel.audio',
          androidNotificationChannelName: 'Rexon Music Playback',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidNotificationIcon: 'mipmap/ic_launcher',
        ),
      );
      _instance = handler;
      await handler._setupSession();
      return handler;
    } catch (_) {
      final fallback = RexonMusicAudioHandler._internal();
      _instance = fallback;
      await fallback._setupSession();
      return fallback;
    }
  }

  static RexonMusicAudioHandler? get instance => _instance;

  late final AndroidEqualizer _equalizer;
  late final AndroidLoudnessEnhancer _loudness;
  late final AudioPlayer _player;

  VoidCallback? onNextRequested;
  VoidCallback? onPrevRequested;
  VoidCallback? onTrackCompleted;

  Timer? _fadeTimer;
  bool _explicitStop = false;

  RexonMusicAudioHandler._internal() {
    _equalizer = AndroidEqualizer();
    _loudness = AndroidLoudnessEnhancer();
    _player = AudioPlayer(
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizer, _loudness],
      ),
    );
    _bindPlayerStreams();
  }

  AudioPlayer get player => _player;

  Future<void> _setupSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      session.becomingNoisyEventStream.listen((_) {
        pause();
      });
    } catch (_) {}
  }

  void _syncMediaItemDuration(Duration? duration) {
    if (duration == null || duration <= Duration.zero) return;
    final current = mediaItem.value;
    if (current == null || current.duration == duration) return;
    mediaItem.add(current.copyWith(duration: duration));
  }

  void _bindPlayerStreams() {
    _player.durationStream.listen((dur) {
      _syncMediaItemDuration(dur);
      _broadcastState();
    });
    _player.playbackEventStream.listen((event) {
      _syncMediaItemDuration(event.duration ?? _player.duration);
      _broadcastState();
    });
    _player.playingStream.listen((_) {
      _broadcastState();
    });
    _player.processingStateStream.listen((state) {
      _broadcastState();
      if (state == ProcessingState.completed) {
        onTrackCompleted?.call();
      }
    });
  }

  void _broadcastState() {
    final playing = _player.playing;
    final proc = _player.processingState;
    final mappedState = switch (proc) {
      // Prevent transient idle states during track switches from tearing down AudioService.
      ProcessingState.idle =>
        (!_explicitStop && mediaItem.value != null)
            ? AudioProcessingState.loading
            : AudioProcessingState.idle,
      ProcessingState.loading => AudioProcessingState.loading,
      ProcessingState.buffering => AudioProcessingState.buffering,
      ProcessingState.ready => AudioProcessingState.ready,
      ProcessingState.completed => AudioProcessingState.completed,
    };
    try {
      playbackState.add(
        PlaybackState(
          controls: [
            MediaControl.skipToPrevious,
            playing ? MediaControl.pause : MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            MediaAction.play,
            MediaAction.pause,
            MediaAction.playPause,
            MediaAction.skipToPrevious,
            MediaAction.skipToNext,
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
            MediaAction.stop,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: mappedState,
          playing: playing,
          updatePosition: _player.position,
          bufferedPosition: _player.bufferedPosition,
          speed: playing ? _player.speed : 0.0,
        ),
      );
    } catch (_) {}
  }

  Future<void> loadAndPlay({
    required MusicTrack track,
    required StreamResolutionInfo stream,
    String? playbackUrlOverride,
    double speed = 1.0,
    bool skipSilence = false,
    bool fadeIn = false,
    bool normalizeAudio = true,
  }) async {
    _explicitStop = false;
    mediaItem.add(
      MediaItem(
        id: track.id,
        title: track.title,
        artist: track.artistText,
        album: track.album ?? 'Rexon Music',
        duration: track.durationSeconds > 0
            ? Duration(seconds: track.durationSeconds)
            : null,
        artUri: track.highResThumbnailUrl != null
            ? Uri.tryParse(track.highResThumbnailUrl!)
            : null,
      ),
    );

    final targetUrl = playbackUrlOverride ?? stream.url;
    final AudioSource source;
    if (stream.isOffline && targetUrl.startsWith('file://')) {
      source = AudioSource.uri(Uri.parse(targetUrl));
    } else if (playbackUrlOverride != null) {
      // Local chunked loopback proxy URL: ExoPlayer reads from 127.0.0.1 over HTTP cleanly.
      source = AudioSource.uri(Uri.parse(targetUrl));
    } else {
      source = AudioSource.uri(
        Uri.parse(targetUrl),
        headers: stream.headers,
      );
    }

    final resolvedDuration =
        await _player.setAudioSource(source).timeout(const Duration(seconds: 20));
    _syncMediaItemDuration(resolvedDuration ?? _player.duration);
    await _player.setSpeed(speed);
    try {
      await _player.setSkipSilenceEnabled(skipSilence);
    } catch (_) {}

    if (normalizeAudio && stream.loudnessDb != null) {
      try {
        await _loudness.setEnabled(true);
        // Gentle ReplayGain-like loudness targeting around -14 LUFS (units in dB).
        final targetGainDb = ((-14.0 - stream.loudnessDb!) * 0.5).clamp(-6.0, 6.0);
        await _loudness.setTargetGain(targetGainDb);
      } catch (_) {}
    } else {
      try {
        await _loudness.setEnabled(false);
      } catch (_) {}
    }

    _fadeTimer?.cancel();
    if (fadeIn) {
      await _player.setVolume(0.05);
      unawaited(_player.play());
      var step = 0;
      _fadeTimer = Timer.periodic(const Duration(milliseconds: 80), (t) async {
        step++;
        final v = (step / 12.0).clamp(0.0, 1.0);
        try {
          await _player.setVolume(v);
        } catch (_) {}
        if (step >= 12) t.cancel();
      });
    } else {
      await _player.setVolume(1.0);
      await _player.play();
    }
  }

  Future<EqHardwareInfo> readEqualizerInfo() async {
    try {
      // AndroidEqualizer.parameters completes only after an audio session attaches;
      // bound with a short timeout so it never deadlocks before the first track loads.
      final params = await _equalizer.parameters
          .timeout(const Duration(milliseconds: 1200));
      return EqHardwareInfo(
        supported: true,
        minDb: params.minDecibels,
        maxDb: params.maxDecibels,
        centerFreqsHz: params.bands.map((b) => b.centerFrequency.round()).toList(),
      );
    } catch (_) {
      return const EqHardwareInfo(supported: false);
    }
  }

  Future<void> applyEqualizer(bool enabled, List<double> gainsDb) async {
    try {
      await _equalizer.setEnabled(enabled);
      if (!enabled) return;
      final params = await _equalizer.parameters;
      final count = params.bands.length;
      for (var i = 0; i < count; i++) {
        final gain = i < gainsDb.length ? gainsDb[i] : 0.0;
        final clamped = gain.clamp(params.minDecibels, params.maxDecibels);
        await params.bands[i].setGain(clamped);
      }
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    _explicitStop = false;
    await _player.play();
    _broadcastState();
  }

  @override
  Future<void> pause() async {
    _fadeTimer?.cancel();
    await _player.pause();
    _broadcastState();
  }

  @override
  Future<void> seek(Duration position) async {
    final dur = _player.duration;
    final target = dur != null && dur > Duration.zero
        ? (position < Duration.zero
            ? Duration.zero
            : (position > dur ? dur : position))
        : (position < Duration.zero ? Duration.zero : position);
    await _player.seek(target);
    _broadcastState();
  }

  @override
  Future<void> skipToNext() async {
    onNextRequested?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position.inSeconds > 4) {
      await seek(Duration.zero);
    } else {
      onPrevRequested?.call();
    }
  }

  @override
  Future<void> stop() async {
    _explicitStop = true;
    _fadeTimer?.cancel();
    await _player.stop();
    _broadcastState();
    await super.stop();
  }
}

typedef VoidCallback = void Function();

