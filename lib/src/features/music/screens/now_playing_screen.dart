import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/music_detail_screen.dart';
import 'package:rexon_home/src/features/music/screens/music_settings_equalizer_screen.dart';
import 'package:rexon_home/src/features/music/widgets/bitchord_player_widgets.dart';
import 'package:rexon_home/src/features/music/widgets/marquee_text.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

class _NowPlayingModalRoute extends PageRoute<void> {
  final ValueNotifier<bool> skipReverseSlide;

  _NowPlayingModalRoute({required this.skipReverseSlide})
      : super(fullscreenDialog: true);

  @override
  bool get opaque => false;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 250);

  @override
  Duration get reverseTransitionDuration => skipReverseSlide.value
      ? Duration.zero
      : const Duration(milliseconds: 220);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return NowPlayingScreen(skipReverseSlide: skipReverseSlide);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (skipReverseSlide.value && animation.status == AnimationStatus.reverse) {
      return const SizedBox.shrink();
    }
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(curved),
      child: RepaintBoundary(child: child),
    );
  }
}

enum _DragAxis { none, vertical, horizontal }

bool _nowPlayingOpen = false;

Future<void> showNowPlayingModal(BuildContext context) async {
  if (_nowPlayingOpen) return;
  _nowPlayingOpen = true;
  final skipReverse = ValueNotifier<bool>(false);
  try {
    await Navigator.of(context).push(
      _NowPlayingModalRoute(skipReverseSlide: skipReverse),
    );
  } finally {
    _nowPlayingOpen = false;
    skipReverse.dispose();
  }
}

enum _NowPlayingMode { player, lyrics, queue }

class NowPlayingScreen extends ConsumerStatefulWidget {
  final ValueNotifier<bool>? skipReverseSlide;

  const NowPlayingScreen({super.key, this.skipReverseSlide});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  _NowPlayingMode _mode = _NowPlayingMode.player;
  double? _dragFraction;
  bool _showTotalDuration = false;
  bool _queueSelectMode = false;
  final Set<int> _selectedQueueIndices = {};
  final ScrollController _lyricsScroll = ScrollController();
  final GlobalKey _activeLyricKey = GlobalKey();
  int _lastScrolledLineIdx = -1;
  final ValueNotifier<double> _dragY = ValueNotifier<double>(0.0);
  final ValueNotifier<double> _artDragX = ValueNotifier<double>(0.0);
  Offset _panTotal = Offset.zero;
  _DragAxis _panAxis = _DragAxis.none;
  late final AnimationController _dismissAnim;
  VoidCallback? _activeAnimListener;
  bool _isDismissing = false;

  @override
  void initState() {
    super.initState();
    _dismissAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    Future.microtask(() {
      if (mounted) {
        ref.read(musicPlayerProvider.notifier).refreshAudioDeviceInfo();
      }
    });
  }

  @override
  void dispose() {
    _clearAnimListener();
    _lyricsScroll.dispose();
    _dragY.dispose();
    _artDragX.dispose();
    _dismissAnim.dispose();
    super.dispose();
  }

  void _clearAnimListener() {
    if (_activeAnimListener != null) {
      _dismissAnim.removeListener(_activeAnimListener!);
      _activeAnimListener = null;
    }
  }

  void _onVerticalDragStart(DragStartDetails _) {
    if (_isDismissing) return;
    _dismissAnim.stop();
    _clearAnimListener();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isDismissing) return;
    final next = _dragY.value + details.delta.dy;
    _dragY.value = next < 0 ? 0.0 : next;
  }

  Future<void> _animateSnapBack() async {
    if (_isDismissing) return;
    final start = _dragY.value;
    if (start <= 0.5) {
      _dragY.value = 0.0;
      return;
    }
    _dismissAnim.stop();
    _clearAnimListener();
    void listener() {
      if (_isDismissing) return;
      _dragY.value =
          start * (1.0 - Curves.easeOutCubic.transform(_dismissAnim.value));
    }
    _activeAnimListener = listener;
    _dismissAnim.addListener(listener);
    _dismissAnim.duration = const Duration(milliseconds: 180);
    try {
      await _dismissAnim.forward(from: 0.0);
      if (!_isDismissing && _activeAnimListener == listener) {
        _dragY.value = 0.0;
      }
    } finally {
      if (_activeAnimListener == listener) {
        _clearAnimListener();
      }
    }
  }

  void _onVerticalDragCancel() {
    unawaited(_animateSnapBack());
  }

  Future<void> _onVerticalDragEnd(DragEndDetails details) async {
    if (_isDismissing) return;
    final vy = details.primaryVelocity ?? 0.0;
    final cur = _dragY.value;
    final screenH = MediaQuery.of(context).size.height;

    if (cur > 80 || vy > 220) {
      await _finishInteractiveDismiss(cur, vy, screenH);
    } else {
      await _animateSnapBack();
    }
  }

  Future<void> _finishInteractiveDismiss(
    double cur,
    double vy,
    double screenH,
  ) async {
    if (_isDismissing) return;
    _isDismissing = true;
    _dismissAnim.stop();
    _clearAnimListener();
    final start = cur;
    void listener() {
      _dragY.value = start +
          (screenH - start) * Curves.easeOutCubic.transform(_dismissAnim.value);
    }
    _activeAnimListener = listener;
    _dismissAnim.addListener(listener);
    _dismissAnim.duration = Duration(
      milliseconds: vy > 900 ? 110 : 155,
    );
    await _dismissAnim.forward(from: 0.0);
    _clearAnimListener();
    widget.skipReverseSlide?.value = true;
    if (mounted) Navigator.of(context).pop();
  }

  void _onPlayerPanStart(DragStartDetails details) {
    if (_isDismissing) return;
    _panTotal = Offset.zero;
    _panAxis = _DragAxis.none;
    _dismissAnim.stop();
    _clearAnimListener();
  }

  void _onPlayerPanUpdate(DragUpdateDetails details) {
    if (_isDismissing) return;
    _panTotal += details.delta;
    if (_panAxis == _DragAxis.none) {
      if (_panTotal.distance < 6.0) return;
      _panAxis = _panTotal.dy.abs() >= _panTotal.dx.abs()
          ? _DragAxis.vertical
          : _DragAxis.horizontal;
    }
    if (_panAxis == _DragAxis.vertical) {
      final next = _dragY.value + details.delta.dy;
      _dragY.value = next < 0 ? 0.0 : next;
    } else if (_panAxis == _DragAxis.horizontal) {
      _artDragX.value = (_artDragX.value + details.delta.dx).clamp(-64.0, 64.0);
    }
  }

  Future<void> _onPlayerPanEnd(
    DragEndDetails details,
    MusicController ctrl,
  ) async {
    if (_isDismissing) return;
    final axis = _panAxis;
    _panAxis = _DragAxis.none;
    _panTotal = Offset.zero;

    if (axis == _DragAxis.horizontal) {
      final vx = details.velocity.pixelsPerSecond.dx;
      final dx = _artDragX.value;
      _artDragX.value = 0;
      if (vx < -280 || dx < -44) {
        HapticFeedback.lightImpact();
        unawaited(ctrl.skipNext());
      } else if (vx > 280 || dx > 44) {
        HapticFeedback.lightImpact();
        unawaited(ctrl.skipPrevious());
      }
      return;
    }

    final vy = details.velocity.pixelsPerSecond.dy;
    final cur = _dragY.value;
    final screenH = MediaQuery.of(context).size.height;
    if (cur > 72 || vy > 200) {
      await _finishInteractiveDismiss(cur, vy, screenH);
    } else {
      await _animateSnapBack();
    }
  }

  void _onPlayerPanCancel() {
    _panAxis = _DragAxis.none;
    _panTotal = Offset.zero;
    _artDragX.value = 0;
    unawaited(_animateSnapBack());
  }

  String _fmtTime(Duration d) {
    final total = max(0, d.inSeconds);
    final mins = total ~/ 60;
    final secs = total % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  String _rightDurationLabel(Duration pos, Duration dur) {
    if (_showTotalDuration) return _fmtTime(dur);
    final remaining = max(0, dur.inSeconds - pos.inSeconds);
    return '-${_fmtTime(Duration(seconds: remaining))}';
  }

  int _findActiveLineIndex(LyricsResult? lyrics, Duration pos) {
    if (lyrics == null || lyrics.lines.isEmpty || !lyrics.isSynced) return -1;
    final ms = pos.inMilliseconds + 180;
    var active = -1;
    for (var i = 0; i < lyrics.lines.length; i++) {
      if (lyrics.lines[i].timeMs <= ms) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  String _playingFromLabel(MusicTrack track, int queueCount) {
    if (track.queueTier == QueueTier.userQueue) return 'Playing from Up Next';
    if (queueCount > 1) return 'Playing from Recents';
    if (track.album != null && track.album!.isNotEmpty) {
      return 'Playing from ${track.album}';
    }
    return 'Playing from Recents';
  }

  void _showQualityDetailSheet(StreamResolutionInfo info) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            color: const Color(0xFF17171A).withValues(alpha: 0.94),
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (info.isLossless)
                      BitChordSvgIcon(
                        svg: BitChordVectors.losslessSvg('#FFFFFF'),
                        width: 24,
                        height: 13,
                      )
                    else
                      const Icon(Icons.headphones_rounded,
                          color: Colors.white, size: 20),
                    const SizedBox(width: 10),
                    Text(
                      info.qualityBadgeText,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  info.technicalSpecText ??
                      '${info.codecLabel} · ${info.kbps} kbps${info.sourceLabel != null ? ' · ${info.sourceLabel}' : ''}',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Source: ${info.sourceLabel ?? info.clientName}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white.withValues(alpha: 0.54),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BitChordQualityPickerScreen(
                            isWifi: true,
                          ),
                        ),
                      );
                    },
                    child: const Text('Streaming Quality Settings'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final track =
        ref.watch(musicPlayerProvider.select((s) => s.currentTrack));

    if (track == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black),
        body: const Center(
          child: Text('No track playing', style: TextStyle(color: Colors.white)),
        ),
      );
    }

    final isLiked =
        ref.watch(musicPlayerProvider.select((s) => s.isLiked(track.id)));
    final isPlaying =
        ref.watch(musicPlayerProvider.select((s) => s.isPlaying));
    final isBuffering =
        ref.watch(musicPlayerProvider.select((s) => s.isBuffering));
    final shuffleEnabled =
        ref.watch(musicPlayerProvider.select((s) => s.shuffleEnabled));
    final repeatMode =
        ref.watch(musicPlayerProvider.select((s) => s.repeatMode));
    final deviceVolume =
        ref.watch(musicPlayerProvider.select((s) => s.deviceVolume));
    final outputDeviceName =
        ref.watch(musicPlayerProvider.select((s) => s.outputDeviceName));
    final error = ref.watch(musicPlayerProvider.select((s) => s.error));
    final autoplayEnabled = ref.watch(
        musicPlayerProvider.select((s) => s.settings.autoplayEnabled));
    final automixEnabled = ref.watch(
        musicPlayerProvider.select((s) => s.settings.automixEnabled));
    final queueLength =
        ref.watch(musicPlayerProvider.select((s) => s.queue.length));
    final queue = _mode == _NowPlayingMode.queue
        ? ref.watch(musicPlayerProvider.select((s) => s.queue))
        : const <MusicTrack>[];
    final currentIndex = _mode == _NowPlayingMode.queue
        ? ref.watch(musicPlayerProvider.select((s) => s.currentIndex))
        : 0;

    final starHex = '#FFFFFF';
    final isLyricsMode = _mode == _NowPlayingMode.lyrics;
    final isQueueMode = _mode == _NowPlayingMode.queue;

    final cachedSheet = RepaintBoundary(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            _AmbientBackdrop(
              url: track.highResThumbnailUrl,
              heavyBlur: _mode != _NowPlayingMode.player,
              fallbackStartColor: rx.briefStart,
            ),
            SafeArea(
              top: false,
              child: Column(
                children: [
                  // ── Dynamic Middle Body (Player vs Lyrics vs Queue) ────────
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: switch (_mode) {
                        _NowPlayingMode.player => _buildMainPlayerBody(
                            context: context,
                            queueCount: queueLength,
                            track: track,
                            ctrl: ctrl,
                            isLiked: isLiked,
                            starHex: starHex,
                          ),
                        _NowPlayingMode.lyrics => _buildLyricsBody(
                            context: context,
                            track: track,
                            ctrl: ctrl,
                            isLiked: isLiked,
                            starHex: starHex,
                          ),
                        _NowPlayingMode.queue => _buildQueueBody(
                            context: context,
                            queue: queue,
                            currentIndex: currentIndex,
                            shuffleEnabled: shuffleEnabled,
                            repeatMode: repeatMode,
                            autoplayEnabled: autoplayEnabled,
                            automixEnabled: automixEnabled,
                            track: track,
                            ctrl: ctrl,
                            isLiked: isLiked,
                            starHex: starHex,
                          ),
                      },
                    ),
                  ),

                  // ── Persistent Scrubber + Quality Badge + Transport + Volume + Bottom Bar ──
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: _onVerticalDragStart,
                    onVerticalDragUpdate: _onVerticalDragUpdate,
                    onVerticalDragEnd: _onVerticalDragEnd,
                    onVerticalDragCancel: _onVerticalDragCancel,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(26, 0, 26, 4),
                      child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (error != null)
                          GestureDetector(
                            onTap: () => unawaited(ctrl.togglePlayPause()),
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Tap to retry · $error',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        Consumer(
                          builder: (_, pRef, _) {
                            final position = pRef.watch(
                                musicPlayerProvider.select((s) => s.position));
                            final duration = pRef.watch(
                                musicPlayerProvider.select((s) => s.duration));
                            final streamInfo = pRef.watch(musicPlayerProvider
                                .select((s) => s.streamInfo));
                            final loadingLossless = pRef.watch(
                                musicPlayerProvider
                                    .select((s) => s.loadingLossless));
                            final durMs = max(1, duration.inMilliseconds);
                            final progress = _dragFraction ??
                                (position.inMilliseconds / durMs)
                                    .clamp(0.0, 1.0);
                            final displayPos = _dragFraction != null
                                ? Duration(
                                    milliseconds:
                                        (_dragFraction! * durMs).round())
                                : position;
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                BitChordThinSlider(
                                  value: progress,
                                  idleHeight: 4.5,
                                  activeHeight: 8.5,
                                  activeAlpha: 0.80,
                                  inactiveAlpha: 0.22,
                                  onChangeStart: (v) =>
                                      setState(() => _dragFraction = v),
                                  onChanged: (v) =>
                                      setState(() => _dragFraction = v),
                                  onChangeEnd: (v) {
                                    final seekMs = (v * durMs).round();
                                    setState(() => _dragFraction = null);
                                    unawaited(ctrl.seekTo(
                                        Duration(milliseconds: seekMs)));
                                  },
                                ),
                                Row(
                                  children: [
                                    Text(
                                      _fmtTime(displayPos),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ],
                                        color:
                                            Colors.white.withValues(alpha: 0.65),
                                      ),
                                    ),
                                    Expanded(
                                      child: Center(
                                        child: BitChordQualityBadge(
                                          streamInfo: streamInfo,
                                          loadingLossless: loadingLossless,
                                          onTap: streamInfo != null
                                              ? () => _showQualityDetailSheet(
                                                  streamInfo)
                                              : null,
                                        ),
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => setState(() =>
                                          _showTotalDuration =
                                              !_showTotalDuration),
                                      child: Text(
                                        _rightDurationLabel(
                                            displayPos, duration),
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                          color: Colors.white
                                              .withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 10),

                        // Transport Row (Exact BitChord big white glyphs, no circular bg)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            BitChordSkipGlyph(
                              isNext: false,
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                unawaited(ctrl.skipPrevious());
                              },
                              width: 50,
                              height: 42,
                              touchWidth: 68,
                              touchHeight: 62,
                              color: Colors.white,
                            ),
                            BitChordPlayPauseGlyph(
                              isPlaying: isPlaying,
                              isBuffering: isBuffering,
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                unawaited(ctrl.togglePlayPause());
                              },
                              iconSize: 66,
                              touchSize: 82,
                              color: Colors.white,
                            ),
                            BitChordSkipGlyph(
                              isNext: true,
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                unawaited(ctrl.skipNext());
                              },
                              width: 50,
                              height: 42,
                              touchWidth: 68,
                              touchHeight: 62,
                              color: Colors.white,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Horizontal Volume Bar Row
                        Row(
                          children: [
                            Icon(
                              Icons.volume_mute_rounded,
                              size: 18,
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: BitChordThinSlider(
                                value: deviceVolume,
                                idleHeight: 5.5,
                                activeHeight: 9.0,
                                activeAlpha: 0.80,
                                inactiveAlpha: 0.22,
                                onChanged: (v) =>
                                    unawaited(ctrl.setDeviceVolume(v)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Icon(
                              Icons.volume_up_rounded,
                              size: 18,
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Bottom 3 Action Icons: LyricsQuote | AirPlay | Queue + Badges
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _CutoutBottomAction(
                              active: isLyricsMode,
                              onTap: () => setState(() {
                                if (!isLyricsMode) _lastScrolledLineIdx = -1;
                                _mode = isLyricsMode
                                    ? _NowPlayingMode.player
                                    : _NowPlayingMode.lyrics;
                              }),
                              builder: (color) => BitChordSvgIcon(
                                svg: BitChordVectors.lyricsQuoteSvg(
                                  BitChordVectors.colorHex(color),
                                ),
                                width: 24,
                                height: 24,
                              ),
                            ),
                            _CutoutBottomAction(
                              active: false,
                              onTap: () =>
                                  unawaited(ctrl.openAudioOutputPicker()),
                              builder: (color) => BitChordSvgIcon(
                                svg: BitChordVectors.airPlaySvg(
                                  BitChordVectors.colorHex(color),
                                ),
                                width: 24,
                                height: 24,
                              ),
                            ),
                            _CutoutBottomAction(
                              active: isQueueMode,
                              onTap: () => setState(() {
                                _queueSelectMode = false;
                                _selectedQueueIndices.clear();
                                _mode = isQueueMode
                                    ? _NowPlayingMode.player
                                    : _NowPlayingMode.queue;
                              }),
                              builder: (color) => BitChordQueueStatusIcon(
                                color: color,
                                shuffleEnabled: shuffleEnabled,
                                repeatMode: repeatMode,
                                autoplayEnabled: autoplayEnabled,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        GestureDetector(
                          onTap: () =>
                              unawaited(ctrl.openAudioOutputPicker()),
                          child: Text(
                            outputDeviceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.62),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                    ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final screenH = MediaQuery.of(context).size.height;
    // Keep a fixed Stack + Transform.translate topology so crossing dy > 0
    // never reparents or disposes active GestureRecognizers mid-drag.
    return Stack(
      fit: StackFit.expand,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _dragY,
          builder: (_, dy, _) {
            if (dy <= 0.5) return const SizedBox.shrink();
            final scrimAlpha =
                (0.75 * (1.0 - (dy / screenH).clamp(0.0, 1.0)))
                    .clamp(0.0, 0.75);
            return ColoredBox(color: Colors.black.withValues(alpha: scrimAlpha));
          },
        ),
        AnimatedBuilder(
          animation: _dragY,
          builder: (_, child) => Transform.translate(
            offset: Offset(0, _dragY.value),
            child: child,
          ),
          child: cachedSheet,
        ),
      ],
    );
  }

  // ── Screenshot 2: Main Player View ─────────────────────────────────────────
  Widget _buildMainPlayerBody({
    required BuildContext context,
    required int queueCount,
    required MusicTrack track,
    required MusicController ctrl,
    required bool isLiked,
    required String starHex,
  }) {
    final screenH = MediaQuery.of(context).size.height;
    final topPad = MediaQuery.of(context).padding.top;
    final heroH = (screenH * 0.49).clamp(320.0, 460.0);

    return GestureDetector(
      key: const ValueKey('mode_player'),
      behavior: HitTestBehavior.translucent,
      onPanStart: _onPlayerPanStart,
      onPanUpdate: _onPlayerPanUpdate,
      onPanEnd: (d) => _onPlayerPanEnd(d, ctrl),
      onPanCancel: _onPlayerPanCancel,
      child: Column(
        children: [
          // Top edge-to-edge faded hero artwork + floating handle & "Playing from..."
          SizedBox(
            height: heroH,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder<double>(
                  valueListenable: _artDragX,
                  builder: (_, dx, child) => Transform.translate(
                    offset: Offset(dx * 0.4, 0),
                    child: child,
                  ),
                  child: RepaintBoundary(
                    child: BitChordArtworkFade(
                      fadeFraction: 0.30,
                      child: MusicArtwork(
                        url: track.highResThumbnailUrl,
                        size: heroH,
                        radius: 0,
                      ),
                    ),
                  ),
                ),
                  // Top pill + "Playing from ..." caption matching Screenshot 2
                  Positioned(
                    top: topPad + 8,
                    left: 0,
                    right: 0,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 38,
                            height: 4.5,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _playingFromLabel(track, queueCount),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withValues(alpha: 0.84),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ),
          const Spacer(),
          // Track Title + Artist + Star + More (···)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 26),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MarqueeText(
                        track.title,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artistText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          color: Colors.white.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    unawaited(ctrl.toggleLike(track));
                  },
                  icon: BitChordSvgIcon(
                    svg: BitChordVectors.starSvg(starHex, filled: isLiked),
                    width: 24,
                    height: 24,
                  ),
                ),
                GestureDetector(
                  onTap: () => _showMoreSheet(context, track),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                    child: const Icon(
                      Icons.more_horiz_rounded,
                      size: 19,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Live clickable single-line synced lyric strip (matches Screenshot 2!)
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 0, 26, 8),
            child: SizedBox(
              height: 24,
              child: _buildLiveLyricPreviewStrip(),
            ),
          ),
        ],
      ),
    );
  }

  // ── Shared Compact Header (Screenshots 3 & 4) ──────────────────────────────
  Widget _buildCompactHeader(
    BuildContext context,
    MusicTrack track,
    MusicController ctrl,
    bool isLiked,
    String starHex,
  ) {
    final topPad = MediaQuery.of(context).padding.top;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: _onVerticalDragStart,
      onVerticalDragUpdate: _onVerticalDragUpdate,
      onVerticalDragEnd: _onVerticalDragEnd,
      onVerticalDragCancel: _onVerticalDragCancel,
      child: Padding(
        padding: EdgeInsets.fromLTRB(26, topPad + 8, 26, 12),
        child: Column(
        children: [
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              GestureDetector(
                onTap: () => setState(() => _mode = _NowPlayingMode.player),
                child: MusicArtwork(
                  url: track.highResThumbnailUrl,
                  size: 52,
                  radius: 8,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _mode = _NowPlayingMode.player),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track.artistText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Colors.white.withValues(alpha: 0.68),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  unawaited(ctrl.toggleLike(track));
                },
                icon: BitChordSvgIcon(
                  svg: BitChordVectors.starSvg(starHex, filled: isLiked),
                  width: 22,
                  height: 22,
                ),
              ),
              GestureDetector(
                onTap: () => _showMoreSheet(context, track),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                  child: const Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildLiveLyricPreviewStrip() {
    return Consumer(
      builder: (_, pRef, _) {
        final lyrics =
            pRef.watch(musicPlayerProvider.select((s) => s.lyrics));
        final position =
            pRef.watch(musicPlayerProvider.select((s) => s.position));
        final idx = _findActiveLineIndex(lyrics, position);
        final line = (lyrics != null && idx >= 0 && idx < lyrics.lines.length)
            ? lyrics.lines[idx].text.trim()
            : '';
        if (line.isEmpty) return const SizedBox.shrink();
        return GestureDetector(
          onTap: () => setState(() {
            _lastScrolledLineIdx = -1;
            _mode = _NowPlayingMode.lyrics;
          }),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: Colors.white.withValues(alpha: 0.54),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── Screenshot 3: Giant Synced Lyrics Mode ─────────────────────────────────
  Widget _buildLyricsBody({
    required BuildContext context,
    required MusicTrack track,
    required MusicController ctrl,
    required bool isLiked,
    required String starHex,
  }) {
    return Consumer(
      key: const ValueKey('mode_lyrics'),
      builder: (context, lRef, _) {
        final lyrics =
            lRef.watch(musicPlayerProvider.select((s) => s.lyrics));
        final lyricsLoading =
            lRef.watch(musicPlayerProvider.select((s) => s.lyricsLoading));
        final position =
            lRef.watch(musicPlayerProvider.select((s) => s.position));
        final prioritizeWord = lRef.watch(musicPlayerProvider
            .select((s) => s.settings.prioritizeSyllableSync));
        final activeLineIdx = _findActiveLineIndex(lyrics, position);

        if (activeLineIdx >= 0 && activeLineIdx != _lastScrolledLineIdx) {
          _lastScrolledLineIdx = activeLineIdx;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_lyricsScroll.hasClients) return;
            final activeCtx = _activeLyricKey.currentContext;
            if (activeCtx != null) {
              unawaited(
                Scrollable.ensureVisible(
                  activeCtx,
                  alignment: 0.44,
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                ),
              );
            } else {
              // Offscreen initial jump when opening Lyrics mid-song, then exact center pass.
              final approxTarget = (activeLineIdx * 92.0)
                  .clamp(0.0, _lyricsScroll.position.maxScrollExtent);
              _lyricsScroll.jumpTo(approxTarget);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final ctx2 = _activeLyricKey.currentContext;
                if (mounted && ctx2 != null) {
                  unawaited(
                    Scrollable.ensureVisible(
                      ctx2,
                      alignment: 0.44,
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutCubic,
                    ),
                  );
                }
              });
            }
          });
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildCompactHeader(context, track, ctrl, isLiked, starHex),
            Expanded(
              child: lyricsLoading && (lyrics == null || lyrics.lines.isEmpty)
                  ? const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  : (lyrics == null || lyrics.lines.isEmpty)
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'No lyrics found',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.78),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () =>
                                      _showLyricsProviderSheet(context),
                                  icon: const Icon(Icons.language_rounded),
                                  label: const Text('Try another provider'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [0.0, 0.08, 0.88, 1.0],
                            colors: [
                              Colors.transparent,
                              Colors.black,
                              Colors.black,
                              Colors.transparent,
                            ],
                          ).createShader(bounds),
                          child: ListView.builder(
                            controller: _lyricsScroll,
                            padding: const EdgeInsets.fromLTRB(26, 96, 26, 130),
                            itemCount: lyrics.lines.length,
                            itemBuilder: (_, idx) {
                              final line = lyrics.lines[idx];
                              final isTracked =
                                  lyrics.isSynced && idx == activeLineIdx;
                              final isActive = isTracked || !lyrics.isSynced;
                              return GestureDetector(
                                key: isTracked ? _activeLyricKey : null,
                                onTap: lyrics.isSynced
                                    ? () => unawaited(ctrl.seekTo(
                                          Duration(milliseconds: line.timeMs),
                                        ))
                                    : null,
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 10),
                                  child: _KaraokeBigLine(
                                    line: line,
                                    isActive: isActive,
                                    positionMs: position.inMilliseconds,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
            ),
            // Floating 🌐 & 文A pills + "Lyrics by <source>" attribution (Screenshot 3!)
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 4, 26, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      GestureDetector(
                        onTap: () => _showLyricsProviderSheet(context),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.14),
                          ),
                          child: const Icon(
                            Icons.language_rounded,
                            size: 20,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => unawaited(
                          ctrl.setPrioritizeSyllableSync(!prioritizeWord),
                        ),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(
                              alpha: prioritizeWord ? 0.34 : 0.14,
                            ),
                          ),
                          child: const Icon(
                            Icons.translate_rounded,
                            size: 19,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (lyrics != null) ...[
                    const SizedBox(height: 10),
                    GestureDetector(
                      onTap: () => _showLyricsProviderSheet(context),
                      child: Text(
                        'Lyrics by ${lyrics.source}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.65),
                          decoration: TextDecoration.underline,
                          decorationColor: Colors.white.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  // ── Screenshot 4: Queue Mode ───────────────────────────────────────────────
  Widget _buildQueueBody({
    required BuildContext context,
    required List<MusicTrack> queue,
    required int currentIndex,
    required bool shuffleEnabled,
    required MusicRepeatMode repeatMode,
    required bool autoplayEnabled,
    required bool automixEnabled,
    required MusicTrack track,
    required MusicController ctrl,
    required bool isLiked,
    required String starHex,
  }) {
    final upcomingStart = currentIndex + 1;
    final upcomingCount = max(0, queue.length - upcomingStart);

    return Column(
      key: const ValueKey('mode_queue'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCompactHeader(context, track, ctrl, isLiked, starHex),

        // 4 Equal Capsule Toggles: Shuffle | Repeat | Autoplay (∞) | Automix (Screenshot 4!)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26),
          child: Row(
            children: [
              _QueueModeCapsule(
                active: shuffleEnabled,
                onTap: () {
                  HapticFeedback.selectionClick();
                  ctrl.toggleShuffle();
                },
                builder: (c) => Icon(Icons.shuffle_rounded, size: 20, color: c),
              ),
              const SizedBox(width: 10),
              _QueueModeCapsule(
                active: repeatMode != MusicRepeatMode.off,
                onTap: () {
                  HapticFeedback.selectionClick();
                  ctrl.cycleRepeat();
                },
                builder: (c) => Icon(
                  repeatMode == MusicRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 20,
                  color: c,
                ),
              ),
              const SizedBox(width: 10),
              _QueueModeCapsule(
                active: autoplayEnabled,
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(ctrl.toggleAutoplay());
                },
                builder: (c) => BitChordSvgIcon(
                  svg: BitChordVectors.infinitySvg(BitChordVectors.colorHex(c)),
                  width: 22,
                  height: 22,
                ),
              ),
              const SizedBox(width: 10),
              _QueueModeCapsule(
                active: automixEnabled,
                onTap: () {
                  HapticFeedback.selectionClick();
                  unawaited(ctrl.toggleAutomix());
                },
                builder: (c) => BitChordSvgIcon(
                  svg: BitChordVectors.autoMixSvg(BitChordVectors.colorHex(c)),
                  width: 21,
                  height: 21,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // "Continue Playing / From AutoPlay" + Select + Queue Add
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 26),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Continue Playing',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      autoplayEnabled ? 'From AutoPlay' : 'From Queue',
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() {
                    if (_queueSelectMode && _selectedQueueIndices.isNotEmpty) {
                      final sorted = _selectedQueueIndices.toList()
                        ..sort((a, b) => b.compareTo(a));
                      for (final idx in sorted) {
                        ctrl.removeFromQueue(idx);
                      }
                      _selectedQueueIndices.clear();
                      _queueSelectMode = false;
                    } else {
                      _queueSelectMode = !_queueSelectMode;
                      _selectedQueueIndices.clear();
                    }
                  });
                },
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    _queueSelectMode
                        ? (_selectedQueueIndices.isEmpty
                            ? 'Done'
                            : 'Remove (${_selectedQueueIndices.length})')
                        : 'Select',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.playlist_add_rounded,
                size: 22,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Draggable Upcoming Queue List
        Expanded(
          child: upcomingCount == 0
              ? Center(
                  child: Text(
                    'Queue is empty',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.56)),
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(26, 2, 26, 6),
                  buildDefaultDragHandles: false,
                  onReorderItem: (oldOffset, newOffset) {
                    var target = newOffset;
                    if (oldOffset < target) target += 0;
                    ctrl.reorderQueue(
                      upcomingStart + oldOffset,
                      upcomingStart +
                          (newOffset > oldOffset ? newOffset + 1 : newOffset),
                    );
                  },
                  itemCount: upcomingCount,
                  itemBuilder: (_, offset) {
                    final absIdx = upcomingStart + offset;
                    final item = queue[absIdx];
                    final selected = _selectedQueueIndices.contains(absIdx);
                    return Container(
                      key: ValueKey('${item.id}_$absIdx'),
                      margin: const EdgeInsets.symmetric(vertical: 5),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          if (_queueSelectMode) {
                            setState(() {
                              if (selected) {
                                _selectedQueueIndices.remove(absIdx);
                              } else {
                                _selectedQueueIndices.add(absIdx);
                              }
                            });
                          } else {
                            unawaited(ctrl.jumpToQueueIndex(absIdx));
                          }
                        },
                        child: Row(
                          children: [
                            if (_queueSelectMode) ...[
                              Icon(
                                selected
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                color: Colors.white
                                    .withValues(alpha: selected ? 0.95 : 0.45),
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                            ],
                            MusicArtwork(
                              url: item.thumbnailUrl,
                              size: 46,
                              radius: 7,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    item.artistText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color:
                                          Colors.white.withValues(alpha: 0.62),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ReorderableDragStartListener(
                              index: offset,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: Icon(
                                  Icons.drag_handle_rounded,
                                  size: 22,
                                  color: Colors.white.withValues(alpha: 0.48),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),

        // Live lyric preview strip above scrubber in Queue mode too (exact match to Screenshot 4!)
        Padding(
          padding: const EdgeInsets.fromLTRB(26, 2, 26, 6),
          child: _buildLiveLyricPreviewStrip(),
        ),
      ],
    );
  }

  // ── More (···) Sheet ───────────────────────────────────────────────────────
  void _showMoreSheet(BuildContext context, MusicTrack track) {
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final libCtrl = ref.read(musicLibraryProvider.notifier);
    final playerState = ref.read(musicPlayerProvider);
    final isDownloaded = ref.read(musicLibraryProvider).downloadedTracks
        .any((t) => t.id == track.id);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Container(
            color: const Color(0xFF17171A).withValues(alpha: 0.94),
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  ListTile(
                    leading: MusicArtwork(url: track.thumbnailUrl, size: 46, radius: 8),
                    title: Text(track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                    subtitle: Text(track.artistText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65))),
                  ),
                  const Divider(height: 1, color: Colors.white12),
                  ListTile(
                    leading: Icon(
                      isDownloaded
                          ? Icons.download_done_rounded
                          : Icons.download_rounded,
                      color: Colors.white,
                    ),
                    title: Text(
                      isDownloaded ? 'Downloaded offline' : 'Download track',
                      style: const TextStyle(color: Colors.white),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      if (!isDownloaded && !track.isLocal) {
                        unawaited(libCtrl.downloadTrack(track));
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.high_quality_rounded,
                        color: Colors.white),
                    title: const Text('Streaming Quality (Wi-Fi)',
                        style: TextStyle(color: Colors.white)),
                    subtitle: Text(playerState.settings.wifiQuality.label,
                        style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.60))),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BitChordQualityPickerScreen(
                            isWifi: true,
                          ),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.language_rounded,
                        color: Colors.white),
                    title: const Text('Choose lyrics provider',
                        style: TextStyle(color: Colors.white)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _showLyricsProviderSheet(context);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.equalizer_rounded,
                        color: Colors.white),
                    title: const Text('Equalizer & Sources',
                        style: TextStyle(color: Colors.white)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const MusicSettingsEqualizerScreen(),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.radio_rounded,
                        color: Colors.white),
                    title: const Text('Start song radio',
                        style: TextStyle(color: Colors.white)),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(ctrl.startRadio(track));
                    },
                  ),
                  if (track.artists.firstOrNull?.browseId != null &&
                      track.artists.firstOrNull!.browseId!.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.person_rounded,
                          color: Colors.white),
                      title: Text('Go to ${track.artistText}',
                          style: const TextStyle(color: Colors.white)),
                      onTap: () {
                        final bid = track.artists.firstOrNull!.browseId!;
                        Navigator.of(ctx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MusicDetailScreen(
                              browseId: bid,
                              initialTitle: track.artistText,
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CutoutBottomAction extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  final Widget Function(Color color) builder;

  const _CutoutBottomAction({
    required this.active,
    required this.onTap,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final glyphColor = active
        ? const Color(0xFF1A1610)
        : Colors.white.withValues(alpha: 0.72);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        width: 40,
        height: 36,
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.78)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Center(child: builder(glyphColor)),
      ),
    );
  }
}

class _QueueModeCapsule extends StatelessWidget {
  final bool active;
  final VoidCallback onTap;
  final Widget Function(Color color) builder;

  const _QueueModeCapsule({
    required this.active,
    required this.onTap,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFF191612) : Colors.white;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          height: 36,
          decoration: BoxDecoration(
            color: active
                ? Colors.white.withValues(alpha: 0.78)
                : Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(child: builder(color)),
        ),
      ),
    );
  }
}

class _KaraokeBigLine extends StatelessWidget {
  final LyricLine line;
  final bool isActive;
  final int positionMs;

  const _KaraokeBigLine({
    required this.line,
    required this.isActive,
    required this.positionMs,
  });

  @override
  Widget build(BuildContext context) {
    if (!isActive || line.words.isEmpty) {
      return Text(
        line.text,
        style: TextStyle(
          fontSize: 27,
          height: 1.24,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          color: isActive
              ? Colors.white
              : Colors.white.withValues(alpha: 0.34),
        ),
      );
    }

    return Text.rich(
      TextSpan(
        children: line.words.map((w) {
          final isSung = positionMs >= w.timeMs;
          return TextSpan(
            text: '${w.text} ',
            style: TextStyle(
              fontSize: 27,
              height: 1.24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              color: isSung
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.44),
            ),
          );
        }).toList(),
      ),
    );
  }
}

int max(int a, int b) => a > b ? a : b;

void _showLyricsProviderSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _LyricsProviderChooserSheet(),
  );
}

class _LyricsProviderChooserSheet extends ConsumerWidget {
  const _LyricsProviderChooserSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(musicPlayerProvider);
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final ordered = MusicLyricsSource.ordered(state.settings.lyricsSourceOrder);
    final enabledSet =
        MusicLyricsSource.enabledSet(state.settings.enabledLyricsSources);
    final currentSource = state.lyrics?.sourceType;

    return DraggableScrollableSheet(
      initialChildSize: 0.68,
      minChildSize: 0.45,
      maxChildSize: 0.9,
      expand: false,
      builder: (ctx, scrollCtrl) {
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              color: const Color(0xFF141820).withValues(alpha: 0.90),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Choose lyrics provider',
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor:
                                Colors.white.withValues(alpha: 0.86),
                          ),
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            showMusicLyricsSourcesSheet(context);
                          },
                          icon: const Icon(Icons.tune_rounded, size: 17),
                          label: const Text('Order'),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      itemCount: ordered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 7),
                      itemBuilder: (_, idx) {
                        final src = ordered[idx];
                        final isCurrent = src == currentSource;
                        final status = state.lyricsProviderStates[src] ??
                            LyricsProviderStatus.notFetched;
                        final isEnabledInSettings = enabledSet.contains(src);
                        final canTap =
                            !isCurrent && status != LyricsProviderStatus.notFound;

                        final statusLabel = switch (status) {
                          _ when isCurrent => 'Current',
                          LyricsProviderStatus.fetching => 'Searching...',
                          LyricsProviderStatus.found =>
                            src.wordSynced ? 'Found · Word-synced' : 'Found',
                          LyricsProviderStatus.notFound => 'Not found',
                          LyricsProviderStatus.notFetched => isEnabledInSettings
                              ? 'Not fetched · Tap to search'
                              : 'Disabled in priority · Tap to fetch anyway',
                        };

                        return Material(
                          color: Colors.white.withValues(
                            alpha: isCurrent ? 0.14 : 0.06,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: canTap
                                ? () async {
                                    HapticFeedback.selectionClick();
                                    final wasFound =
                                        status == LyricsProviderStatus.found;
                                    if (wasFound && ctx.mounted) {
                                      Navigator.of(ctx).pop();
                                    }
                                    final ok =
                                        await ctrl.selectLyricsProvider(src);
                                    if (ok && !wasFound && ctx.mounted) {
                                      Navigator.of(ctx).pop();
                                    }
                                  }
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(
                                        alpha: isCurrent ? 0.20 : 0.09,
                                      ),
                                    ),
                                    child: Center(
                                      child: isCurrent
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: 20,
                                              color: Colors.white,
                                            )
                                          : switch (status) {
                                              LyricsProviderStatus.fetching =>
                                                const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              LyricsProviderStatus.found =>
                                                Icon(
                                                  Icons.check_rounded,
                                                  size: 20,
                                                  color: Colors.white
                                                      .withValues(alpha: 0.78),
                                                ),
                                              LyricsProviderStatus.notFound =>
                                                Icon(
                                                  Icons.close_rounded,
                                                  size: 20,
                                                  color: Colors.white
                                                      .withValues(alpha: 0.36),
                                                ),
                                              LyricsProviderStatus.notFetched =>
                                                Icon(
                                                  Icons.search_rounded,
                                                  size: 20,
                                                  color: Colors.white
                                                      .withValues(alpha: 0.72),
                                                ),
                                            },
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          src.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: isCurrent
                                                ? FontWeight.w700
                                                : FontWeight.w600,
                                            color: Colors.white.withValues(
                                              alpha: status ==
                                                      LyricsProviderStatus
                                                          .notFound
                                                  ? 0.45
                                                  : (isCurrent ? 1.0 : 0.88),
                                            ),
                                          ),
                                        ),
                                        Text(
                                          statusLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Colors.white.withValues(
                                              alpha: isCurrent ? 0.72 : 0.52,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AmbientBackdrop extends StatefulWidget {
  final String? url;
  final bool heavyBlur;
  final Color fallbackStartColor;

  const _AmbientBackdrop({
    required this.url,
    required this.heavyBlur,
    required this.fallbackStartColor,
  });

  @override
  State<_AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<_AmbientBackdrop> {
  bool _useFallback = false;

  @override
  void didUpdateWidget(covariant _AmbientBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _useFallback = false;
  }

  @override
  Widget build(BuildContext context) {
    final primaryUrl = artworkAt(widget.url, px: 136);
    final fallbackUrl = youTubeThumbnailFallback(primaryUrl);
    final activeUrl =
        (_useFallback && fallbackUrl != null) ? fallbackUrl : primaryUrl;

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [widget.fallbackStartColor, const Color(0xFF0A0D14)],
              ),
            ),
          ),
          if (activeUrl != null && activeUrl.isNotEmpty)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: Transform.scale(
                key: ValueKey(activeUrl),
                scale: 1.24,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(
                    sigmaX: widget.heavyBlur ? 24 : 18,
                    sigmaY: widget.heavyBlur ? 24 : 18,
                  ),
                  child: Image.network(
                    activeUrl,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.low,
                    width: double.infinity,
                    height: double.infinity,
                    errorBuilder: (_, _, _) {
                      if (!_useFallback &&
                          fallbackUrl != null &&
                          fallbackUrl != activeUrl) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) setState(() => _useFallback = true);
                        });
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: widget.heavyBlur ? 0.56 : 0.34),
                  Colors.black.withValues(alpha: widget.heavyBlur ? 0.62 : 0.44),
                  Colors.black.withValues(alpha: widget.heavyBlur ? 0.72 : 0.56),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
