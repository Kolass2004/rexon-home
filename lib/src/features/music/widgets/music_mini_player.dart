import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/now_playing_screen.dart';
import 'package:rexon_home/src/features/music/widgets/bitchord_player_widgets.dart';
import 'package:rexon_home/src/features/music/widgets/marquee_text.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

/// BitChord-style floating frosted blur glass MiniPlayer pill.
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final glassArt = artworkAt(track.thumbnailUrl, px: 160);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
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
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
              child: Stack(
                children: [
                  if (glassArt != null && glassArt.isNotEmpty)
                    Positioned.fill(
                      child: Opacity(
                        opacity: isDark ? 0.18 : 0.14,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                          child: Image.network(
                            glassArt,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? [
                                const Color(0xFF242830).withValues(alpha: 0.64),
                                const Color(0xFF14171D).withValues(alpha: 0.56),
                              ]
                            : [
                                Colors.white.withValues(alpha: 0.68),
                                Colors.white.withValues(alpha: 0.52),
                              ],
                      ),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.78),
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 8, 7),
                          child: Row(
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: MusicArtwork(
                                  key: ValueKey(track.id),
                                  url: track.thumbnailUrl,
                                  size: 42,
                                  radius: 10,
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
                                        color: error != null
                                            ? rx.danger
                                            : rx.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 4),
                              BitChordPlayPauseGlyph(
                                isPlaying: isPlaying,
                                isBuffering: isBuffering,
                                onPressed: () => ref
                                    .read(musicPlayerProvider.notifier)
                                    .togglePlayPause(),
                                iconSize: 28,
                                touchSize: 38,
                                color: rx.textPrimary,
                              ),
                              BitChordSkipGlyph(
                                isNext: true,
                                onPressed: () => ref
                                    .read(musicPlayerProvider.notifier)
                                    .skipNext(),
                                width: 26,
                                height: 22,
                                touchWidth: 38,
                                touchHeight: 38,
                                color: rx.textPrimary,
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
                            minHeight: 2.2,
                            backgroundColor: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.06),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              rx.accent.withValues(alpha: 0.85),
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
        ),
      ),
    );
  }
}
