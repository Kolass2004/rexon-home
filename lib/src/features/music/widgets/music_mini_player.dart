import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/now_playing_screen.dart';
import 'package:rexon_home/src/features/music/widgets/bitchord_controls.dart';
import 'package:rexon_home/src/features/music/widgets/marquee_text.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

class MusicMiniPlayer extends ConsumerWidget {
  const MusicMiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(musicPlayerProvider.select((s) => s.currentTrack));
    if (track == null) return const SizedBox.shrink();

    final isPlaying = ref.watch(musicPlayerProvider.select((s) => s.isPlaying));
    final isBuffering =
        ref.watch(musicPlayerProvider.select((s) => s.isBuffering));
    final position = ref.watch(musicPlayerProvider.select((s) => s.position));
    final duration = ref.watch(musicPlayerProvider.select((s) => s.duration));
    final error = ref.watch(musicPlayerProvider.select((s) => s.error));

    final rx = context.rx;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: GestureDetector(
        onTap: () => showNowPlayingModal(context),
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -250) {
            unawaited(ref.read(musicPlayerProvider.notifier).skipNext());
          } else if (v > 250) {
            unawaited(ref.read(musicPlayerProvider.notifier).skipPrevious());
          }
        },
        child: OneUiCard(
          radius: 22,
          color: rx.surface,
          border: BorderSide(color: rx.border, width: 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 8, 6),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: MusicArtwork(
                        key: ValueKey(track.id),
                        url: track.thumbnailUrl,
                        size: 44,
                        radius: 12,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MarqueeText(
                            track.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            error != null
                                ? 'Playback error · Tap to retry'
                                : track.artistText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: error != null ? rx.danger : rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    BitchordPlayPauseButton(
                      isPlaying: isPlaying,
                      isBuffering: isBuffering,
                      onPressed: () =>
                          ref.read(musicPlayerProvider.notifier).togglePlayPause(),
                      size: 40,
                      iconSize: 28,
                      iconColor: rx.textPrimary,
                      circularFill: false,
                    ),
                    BitchordSkipButton(
                      isNext: true,
                      onPressed: () =>
                          ref.read(musicPlayerProvider.notifier).skipNext(),
                      color: rx.textSecondary,
                      iconSize: 25,
                    ),
                  ],
                ),
              ),
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(22),
                ),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 2.5,
                  backgroundColor: rx.card,
                  color: rx.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
