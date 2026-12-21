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
import 'package:rexon_home/src/features/music/widgets/bitchord_controls.dart';
import 'package:rexon_home/src/features/music/widgets/marquee_text.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

Future<void> showNowPlayingModal(BuildContext context) async {
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => const NowPlayingScreen(),
    ),
  );
}

enum _NowPlayingMode { player, lyrics, queue }

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  _NowPlayingMode _mode = _NowPlayingMode.player;
  double? _dragSeconds;
  double _artDragDx = 0;
  final ScrollController _lyricsScroll = ScrollController();
  int _lastScrolledLineIdx = -1;

  @override
  void dispose() {
    _lyricsScroll.dispose();
    super.dispose();
  }

  String _fmtDuration(Duration d) {
    final total = d.inSeconds;
    if (total < 0) return '0:00';
    final mins = total ~/ 60;
    final secs = total % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final state = ref.watch(musicPlayerProvider);
    final track = state.currentTrack;
    final ctrl = ref.read(musicPlayerProvider.notifier);

    if (track == null) {
      return Scaffold(
        backgroundColor: rx.bg,
        appBar: AppBar(backgroundColor: rx.bg),
        body: const Center(child: Text('No track playing')),
      );
    }

    final isLiked = state.isLiked(track.id);
    final isDownloaded = ref.watch(
      musicLibraryProvider.select(
        (s) => s.downloadedTracks.any((t) => t.id == track.id),
      ),
    );
    final dlTask = ref.watch(
      musicLibraryProvider.select((s) => s.activeDownloads[track.id]),
    );

    final durSec = max(1, state.duration.inSeconds);
    final sliderVal =
        (_dragSeconds ?? state.position.inSeconds.toDouble()).clamp(0.0, durSec.toDouble());

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _BlurredAlbumBackdrop(
            url: track.highResThumbnailUrl,
            fallbackStartColor: rx.briefStart,
          ),
          SafeArea(
            child: Column(
              children: [
                // Top bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 30,
                          color: Colors.white,
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _ModeTabPill(
                                    label: 'Song',
                                    selected: _mode == _NowPlayingMode.player,
                                    onTap: () =>
                                        setState(() => _mode = _NowPlayingMode.player),
                                  ),
                                  _ModeTabPill(
                                    label: 'Lyrics',
                                    selected: _mode == _NowPlayingMode.lyrics,
                                    onTap: () =>
                                        setState(() => _mode = _NowPlayingMode.lyrics),
                                  ),
                                  _ModeTabPill(
                                    label: 'Queue',
                                    selected: _mode == _NowPlayingMode.queue,
                                    onTap: () =>
                                        setState(() => _mode = _NowPlayingMode.queue),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            showMusicTrackActionsSheet(context, ref, track),
                        icon: const Icon(
                          Icons.more_horiz_rounded,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),

              if (state.error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                  child: OneUiCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    color: rx.danger.withValues(alpha: 0.14),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline_rounded, color: rx.danger, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.error!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: rx.danger),
                          ),
                        ),
                        TextButton(
                          onPressed: () => ctrl.jumpToQueueIndex(state.currentIndex),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),

              // Main Content Area
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: switch (_mode) {
                    _NowPlayingMode.player => _buildPlayerBody(
                        context,
                        rx,
                        state,
                        track,
                        isLiked,
                        isDownloaded,
                        dlTask,
                        sliderVal,
                        durSec,
                      ),
                    _NowPlayingMode.lyrics => _buildLyricsBody(rx, state, track),
                    _NowPlayingMode.queue => _buildQueueBody(rx, state, ctrl),
                  },
                ),
              ),

              if (_mode != _NowPlayingMode.player)
                _buildCompactTransportBar(rx, state, track, ctrl),

              // Bottom Quick Feature Strip
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: _QuickActionChip(
                        icon: Icons.speed_rounded,
                        label: '${state.settings.playbackSpeed.toStringAsFixed(1)}x',
                        active: (state.settings.playbackSpeed - 1.0).abs() > 0.05,
                        onTap: () => _showSpeedDialog(context, state.settings.playbackSpeed),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _QuickActionChip(
                        icon: Icons.bedtime_rounded,
                        label: state.sleepAfterCurrentTrack
                            ? 'Track end'
                            : (state.sleepTimerEndsAt != null
                                ? '${state.sleepTimerEndsAt!.difference(DateTime.now()).inMinutes.clamp(1, 999)}m'
                                : 'Timer'),
                        active: state.sleepTimerEndsAt != null ||
                            state.sleepAfterCurrentTrack,
                        onTap: () => _showSleepTimerSheet(context, state),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _QuickActionChip(
                        icon: Icons.equalizer_rounded,
                        label: 'EQ',
                        active: state.settings.eqEnabled,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const MusicSettingsEqualizerScreen(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _QuickActionChip(
                        icon: Icons.info_outline_rounded,
                        label: state.streamInfo?.codecLabel ?? 'Stats',
                        active: false,
                        onTap: () => _showStatsForNerds(context, state, track),
                      ),
                    ),
                  ],
                ),
              ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerBody(
    BuildContext context,
    RexonColors rx,
    MusicPlayerState state,
    MusicTrack track,
    bool isLiked,
    bool isDownloaded,
    DownloadTaskState? dlTask,
    double sliderVal,
    int durSec,
  ) {
    final ctrl = ref.read(musicPlayerProvider.notifier);
    final artistId =
        track.artists.where((a) => a.browseId != null).firstOrNull?.browseId;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const Spacer(flex: 1),
          // Large One UI Album Artwork with BitChord play/pause spring & swipe-to-skip
          GestureDetector(
            onHorizontalDragUpdate: (d) {
              setState(() => _artDragDx = (_artDragDx + d.delta.dx).clamp(-110.0, 110.0));
            },
            onHorizontalDragEnd: (d) {
              final dx = _artDragDx;
              final vel = d.primaryVelocity ?? 0;
              setState(() => _artDragDx = 0);
              if (dx < -55 || vel < -380) {
                unawaited(ctrl.skipNext());
              } else if (dx > 55 || vel > 380) {
                unawaited(ctrl.skipPrevious());
              }
            },
            onHorizontalDragCancel: () => setState(() => _artDragDx = 0),
            child: AnimatedSlide(
              offset: Offset(_artDragDx / 320.0, 0),
              duration: _artDragDx == 0
                  ? const Duration(milliseconds: 280)
                  : Duration.zero,
              curve: Curves.easeOutBack,
              child: AnimatedScale(
                scale: state.isPlaying ? 1.0 : 0.87,
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutBack,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 340),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: state.isPlaying ? 0.42 : 0.22,
                        ),
                        blurRadius: state.isPlaying ? 38 : 20,
                        offset: Offset(0, state.isPlaying ? 18 : 8),
                      ),
                    ],
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.94, end: 1.0).animate(anim),
                        child: child,
                      ),
                    ),
                    child: MusicArtwork(
                      key: ValueKey('hero_${track.id}'),
                      url: track.highResThumbnailUrl,
                      size: (MediaQuery.sizeOf(context).width - 68).clamp(210.0, 320.0),
                      radius: 28,
                      targetPx: 1200,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Spacer(flex: 2),
          // Title, Artist & Quick Love / Download
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MarqueeText(
                      track.title,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        height: 1.18,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 5),
                    GestureDetector(
                      onTap: artistId == null
                          ? null
                          : () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MusicDetailScreen(
                                    browseId: artistId,
                                    initialTitle: track.artistText,
                                  ),
                                ),
                              );
                            },
                      child: MarqueeText(
                        track.artistText,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (!track.isLocal) ...[
                if (dlTask != null && !dlTask.isComplete && dlTask.error == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  IconButton(
                    onPressed: () {
                      if (isDownloaded) {
                        unawaited(ref
                            .read(musicLibraryProvider.notifier)
                            .deleteDownload(track.id));
                      } else {
                        unawaited(ref
                            .read(musicLibraryProvider.notifier)
                            .downloadTrack(track));
                      }
                    },
                    icon: Icon(
                      isDownloaded
                          ? Icons.offline_pin_rounded
                          : Icons.download_for_offline_outlined,
                      color: isDownloaded
                          ? const Color(0xFF4ADE80)
                          : Colors.white.withValues(alpha: 0.85),
                      size: 26,
                    ),
                  ),
                IconButton(
                  onPressed: () => ctrl.toggleLike(track),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isLiked
                        ? const Color(0xFFF87171)
                        : Colors.white.withValues(alpha: 0.85),
                    size: 26,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          // Seekbar
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: Slider(
              value: sliderVal,
              min: 0,
              max: durSec.toDouble(),
              activeColor: Colors.white,
              inactiveColor: Colors.white.withValues(alpha: 0.25),
              onChanged: (v) => setState(() => _dragSeconds = v),
              onChangeEnd: (v) {
                setState(() => _dragSeconds = null);
                unawaited(ctrl.seekTo(Duration(seconds: v.round())));
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _fmtDuration(Duration(seconds: sliderVal.round())),
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
                if (state.streamInfo != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${state.streamInfo!.kbps}k ${state.streamInfo!.codecLabel}',
                      style: const TextStyle(
                        fontFamily: AppTheme.monoFont,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                Text(
                  _fmtDuration(state.duration),
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Transport Controls
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: ctrl.toggleShuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 24,
                  color: state.shuffleEnabled
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.48),
                ),
              ),
              BitchordSkipButton(
                isNext: false,
                onPressed: ctrl.skipPrevious,
                color: Colors.white,
                iconSize: 38,
              ),
              BitchordPlayPauseButton(
                isPlaying: state.isPlaying,
                isBuffering: state.isBuffering,
                onPressed: ctrl.togglePlayPause,
                size: 72,
                iconSize: 38,
                backgroundColor: Colors.white,
                iconColor: Colors.black87,
              ),
              BitchordSkipButton(
                isNext: true,
                onPressed: ctrl.skipNext,
                color: Colors.white,
                iconSize: 38,
              ),
              IconButton(
                onPressed: ctrl.cycleRepeat,
                icon: Icon(
                  state.repeatMode == MusicRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 24,
                  color: state.repeatMode != MusicRepeatMode.off
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.48),
                ),
              ),
            ],
          ),
          const Spacer(flex: 1),
        ],
      ),
    );
  }

  Widget _buildLyricsBody(
    RexonColors rx,
    MusicPlayerState state,
    MusicTrack track,
  ) {
    if (state.lyricsLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final res = state.lyrics;
    if (res == null || res.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lyrics_outlined,
                size: 48,
                color: Colors.white.withValues(alpha: 0.65),
              ),
              const SizedBox(height: 12),
              const Text(
                'No lyrics available for this track',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Checked SimpMusic, BetterLyrics, LyricsPlus, LRCLIB & YouTube Music.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final posMs = state.position.inMilliseconds;
    var activeIdx = -1;
    if (res.isSynced) {
      for (var i = 0; i < res.lines.length; i++) {
        if (res.lines[i].timeMs <= posMs) {
          activeIdx = i;
        } else {
          break;
        }
      }
      if (activeIdx >= 0 && activeIdx != _lastScrolledLineIdx) {
        _lastScrolledLineIdx = activeIdx;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_lyricsScroll.hasClients) {
            final target = (activeIdx * 60.0 - 150.0)
                .clamp(0.0, _lyricsScroll.position.maxScrollExtent);
            _lyricsScroll.animateTo(
              target,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeOutCubic,
            );
          }
        });
      }
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${res.source}${res.isSynced ? " · Synced" : ""}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                onPressed: () {
                  final text = res.lines.map((l) => l.text).join('\n');
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Lyrics copied to clipboard')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _lyricsScroll,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 48),
            itemCount: res.lines.length,
            itemBuilder: (_, idx) {
              final line = res.lines[idx];
              final isCurrent = idx == activeIdx;
              final isPast = res.isSynced && idx < activeIdx;

              return GestureDetector(
                onTap: res.isSynced && line.timeMs > 0
                    ? () => ref
                        .read(musicPlayerProvider.notifier)
                        .seekTo(Duration(milliseconds: line.timeMs))
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: line.words.isNotEmpty && isCurrent
                      ? RichText(
                          text: TextSpan(
                            children: line.words.map((w) {
                              final sung = posMs >= w.timeMs;
                              return TextSpan(
                                text: w.text,
                                style: TextStyle(
                                  fontFamily: AppTheme.bodyFont,
                                  fontSize: 23,
                                  height: 1.35,
                                  fontWeight: FontWeight.w800,
                                  color: sung
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.42),
                                ),
                              );
                            }).toList(),
                          ),
                        )
                      : AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: TextStyle(
                            fontFamily: AppTheme.bodyFont,
                            fontSize: isCurrent ? 23 : 19,
                            height: 1.35,
                            fontWeight:
                                isCurrent ? FontWeight.w800 : FontWeight.w600,
                            color: isCurrent
                                ? Colors.white
                                : (isPast
                                    ? Colors.white.withValues(alpha: 0.42)
                                    : Colors.white.withValues(alpha: 0.62)),
                          ),
                          child: Text(line.text),
                        ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildQueueBody(
    RexonColors rx,
    MusicPlayerState state,
    MusicController ctrl,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
          child: Text(
            'Up Next (${state.queue.length} tracks)',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
            itemCount: state.queue.length,
            onReorderItem: (oldIdx, newIdx) =>
                ctrl.reorderQueue(oldIdx, newIdx > oldIdx ? newIdx + 1 : newIdx),
            itemBuilder: (_, idx) {
              final item = state.queue[idx];
              final isCurrent = idx == state.currentIndex;
              final tierLabel = switch (item.queueTier) {
                QueueTier.userQueue => 'Queued',
                QueueTier.context => 'Playing From',
                QueueTier.autoplay => 'Autoplay',
              };
              return Container(
                key: ValueKey('q_${item.id}_$idx'),
                margin: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  color: isCurrent
                      ? Colors.white.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: isCurrent ? 0.35 : 0.12),
                    width: 0.8,
                  ),
                ),
                child: ListTile(
                  leading: MusicArtwork(url: item.thumbnailUrl, size: 46, radius: 12),
                  title: Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  subtitle: Text(
                    '${item.artistText} · $tierLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isCurrent)
                        IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Colors.white.withValues(alpha: 0.7),
                          ),
                          onPressed: () => ctrl.removeFromQueue(idx),
                        ),
                      ReorderableDragStartListener(
                        index: idx,
                        child: Icon(
                          Icons.drag_handle_rounded,
                          color: Colors.white.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                  onTap: () => unawaited(ctrl.jumpToQueueIndex(idx)),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCompactTransportBar(
    RexonColors rx,
    MusicPlayerState state,
    MusicTrack track,
    MusicController ctrl,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18), width: 0.8),
        ),
        child: Row(
          children: [
            MusicArtwork(url: track.thumbnailUrl, size: 42, radius: 10),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  MarqueeText(
                    track.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    track.artistText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                ],
              ),
            ),
            BitchordSkipButton(
              isNext: false,
              onPressed: ctrl.skipPrevious,
              color: Colors.white,
              iconSize: 26,
            ),
            BitchordPlayPauseButton(
              isPlaying: state.isPlaying,
              isBuffering: state.isBuffering,
              onPressed: ctrl.togglePlayPause,
              size: 40,
              iconSize: 28,
              iconColor: Colors.white,
              circularFill: false,
            ),
            BitchordSkipButton(
              isNext: true,
              onPressed: ctrl.skipNext,
              color: Colors.white,
              iconSize: 26,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSpeedDialog(BuildContext context, double current) async {
    const speeds = [0.5, 0.75, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Playback Speed',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: context.rx.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: speeds
                    .map((sp) => ChoiceChip(
                          label: Text('${sp}x'),
                          selected: (current - sp).abs() < 0.02,
                          onSelected: (_) {
                            Navigator.pop(ctx);
                            unawaited(ref
                                .read(musicPlayerProvider.notifier)
                                .setPlaybackSpeed(sp));
                          },
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSleepTimerSheet(
    BuildContext context,
    MusicPlayerState state,
  ) async {
    final ctrl = ref.read(musicPlayerProvider.notifier);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 14),
            Text(
              'Sleep Timer',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: context.rx.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            for (final mins in const [15, 30, 45, 60])
              ListTile(
                title: Text('$mins minutes'),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.setSleepTimer(mins);
                },
              ),
            ListTile(
              title: const Text('Stop after current track'),
              trailing: state.sleepAfterCurrentTrack
                  ? Icon(Icons.check_rounded, color: context.rx.accent)
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                ctrl.setSleepTimer(null, afterCurrentTrack: true);
              },
            ),
            if (state.sleepTimerEndsAt != null || state.sleepAfterCurrentTrack)
              ListTile(
                title: Text(
                  'Turn off timer',
                  style: TextStyle(color: context.rx.danger),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ctrl.setSleepTimer(null);
                },
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Future<void> _showStatsForNerds(
    BuildContext context,
    MusicPlayerState state,
    MusicTrack track,
  ) async {
    final info = state.streamInfo;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Stats for Nerds'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Video ID: ${track.id}'),
            Text('Client: ${info?.clientName ?? "N/A"}'),
            Text('Codec: ${info?.codecLabel ?? "Unknown"} (${info?.kbps ?? 0} kbps)'),
            Text('MIME: ${info?.mimeType ?? "N/A"}'),
            if (info?.loudnessDb != null)
              Text('Loudness: ${info!.loudnessDb!.toStringAsFixed(1)} dB'),
            Text('Offline Source: ${info?.isOffline == true ? "Yes" : "Stream"}'),
            Text('Playback Speed: ${state.settings.playbackSpeed}x'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

int max(int a, int b) => a > b ? a : b;

class _ModeTabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? Colors.black87
                : Colors.white.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}

class _QuickActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _QuickActionChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: active ? 0.5 : 0.18),
            width: 0.8,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BlurredAlbumBackdrop extends StatefulWidget {
  final String? url;
  final Color fallbackStartColor;

  const _BlurredAlbumBackdrop({
    required this.url,
    required this.fallbackStartColor,
  });

  @override
  State<_BlurredAlbumBackdrop> createState() => _BlurredAlbumBackdropState();
}

class _BlurredAlbumBackdropState extends State<_BlurredAlbumBackdrop> {
  bool _useFallback = false;

  @override
  void didUpdateWidget(covariant _BlurredAlbumBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _useFallback = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryUrl = artworkAt(widget.url, px: 544);
    final fallbackUrl = youTubeThumbnailFallback(primaryUrl);
    final activeUrl = (_useFallback && fallbackUrl != null) ? fallbackUrl : primaryUrl;

    return Stack(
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
            duration: const Duration(milliseconds: 450),
            child: Transform.scale(
              key: ValueKey(activeUrl),
              scale: 1.18,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 55, sigmaY: 55),
                child: Image.network(
                  activeUrl,
                  fit: BoxFit.cover,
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
                Colors.black.withValues(alpha: 0.38),
                Colors.black.withValues(alpha: 0.54),
                Colors.black.withValues(alpha: 0.78),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
