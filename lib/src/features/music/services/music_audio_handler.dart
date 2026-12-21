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
  bool _eqHardwareEnabled = false;
  bool _loudnessHardwareEnabled = false;
  List<double> _currentEqGains = const [];
  Future<void> _eqQueue = Future.value();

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
        if (!_loudnessHardwareEnabled) {
          await _loudness.setEnabled(true);
          _loudnessHardwareEnabled = true;
        }
        // Gentle ReplayGain-like loudness targeting around -14 LUFS (units in dB).
        final targetGainDb = ((-14.0 - stream.loudnessDb!) * 0.5).clamp(-6.0, 6.0);
        await _loudness.setTargetGain(targetGainDb);
      } catch (_) {}
    } else if (_loudnessHardwareEnabled) {
      try {
        // Set 0.0 dB gain rather than calling AudioEffect.setEnabled(false) mid-session
        // to avoid Android AudioEffect HAL teardown clicks on the speaker path.
        await _loudness.setTargetGain(0.0);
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

  /// Applies hardware EQ state cleanly without AudioFlinger EffectProxy speaker glitches.
  /// On Android devices whose EqualizerBundle HAL pops/buzzes the speaker DAC on
  /// `AudioEffect.setEnabled(false)`, turning EQ off smoothly ramps all band gains to
  /// 0.0 dB (unity flat pass-through) instead of calling `setEnabled(false)` mid-session.
  Future<void> applyEqualizer(bool enabled, List<double> gainsDb) {
    final snapshot = List<double>.from(gainsDb);
    final next = _eqQueue.then((_) => _applyEqualizerSerial(enabled, snapshot));
    _eqQueue = next.catchError((_) {});
    return next;
  }

  Future<void> _applyEqualizerSerial(bool enabled, List<double> gainsDb) async {
    try {
      if (!enabled) {
        if (!_eqHardwareEnabled) return;
        // Ramp existing gains smoothly to 0.0 dB unity flat without calling
        // _equalizer.setEnabled(false) so the HAL never performs an effect teardown pop.
        final params = await _equalizer.parameters
            .timeout(const Duration(milliseconds: 1000));
        final count = params.bands.length;
        final start = List<double>.generate(
          count,
          (i) => i < _currentEqGains.length ? _currentEqGains[i] : 0.0,
        );
        for (final scale in const [0.65, 0.35, 0.12, 0.0]) {
          for (var i = 0; i < count; i++) {
            final g = (start[i] * scale).clamp(params.minDecibels, params.maxDecibels);
            await params.bands[i].setGain(g);
          }
          if (scale > 0.0) {
            await Future<void>.delayed(const Duration(milliseconds: 12));
          }
        }
        _currentEqGains = List<double>.filled(count, 0.0);
        return;
      }

      if (!_eqHardwareEnabled) {
        await _equalizer.setEnabled(true);
        _eqHardwareEnabled = true;
      }

      final params = await _equalizer.parameters
          .timeout(const Duration(milliseconds: 1000));
      final count = params.bands.length;
      final target = List<double>.generate(count, (i) {
        final raw = i < gainsDb.length ? gainsDb[i] : 0.0;
        return raw.clamp(params.minDecibels, params.maxDecibels);
      });
      final start = List<double>.generate(
        count,
        (i) => i < _currentEqGains.length ? _currentEqGains[i] : 0.0,
      );

      final maxDelta = List<double>.generate(
        count,
        (i) => (target[i] - start[i]).abs(),
      ).fold<double>(0.0, (a, b) => a > b ? a : b);

      if (maxDelta > 1.5) {
        // Glide between large preset jumps or Off->On transitions cleanly.
        for (final t in const [0.35, 0.70, 1.0]) {
          for (var i = 0; i < count; i++) {
            final g = (start[i] + (target[i] - start[i]) * t)
                .clamp(params.minDecibels, params.maxDecibels);
            await params.bands[i].setGain(g);
          }
          if (t < 1.0) {
            await Future<void>.delayed(const Duration(milliseconds: 12));
          }
        }
      } else {
        for (var i = 0; i < count; i++) {
          await params.bands[i].setGain(target[i]);
        }
      }
      _currentEqGains = target;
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

