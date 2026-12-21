import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/music_detail_screen.dart';

/// Monochrome BitChord accent helpers: pure white in dark mode, high-contrast ink in light mode.
Color musicMonoAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : const Color(0xFF141820);

Color musicMonoOnAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF0A0D14)
        : Colors.white;

Color musicMonoSoftBg(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.black.withValues(alpha: 0.06);

/// Overrides Material blue `primary`/`secondary` accents inside Music screens with monochrome white/ink.
class MusicMonoThemeScope extends StatelessWidget {
  final Widget child;

  const MusicMonoThemeScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final isDark = base.brightness == Brightness.dark;
    final fg = isDark ? Colors.white : const Color(0xFF141820);
    final onFg = isDark ? const Color(0xFF0A0D14) : Colors.white;
    final softBg = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    final inactiveTrack = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.black.withValues(alpha: 0.16);

    return Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          primary: fg,
          onPrimary: onFg,
          secondary: fg,
          onSecondary: onFg,
          primaryContainer: softBg,
          onPrimaryContainer: fg,
          surfaceTint: Colors.transparent,
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: fg,
          linearTrackColor: inactiveTrack,
        ),
        sliderTheme: base.sliderTheme.copyWith(
          activeTrackColor: fg,
          inactiveTrackColor: inactiveTrack,
          thumbColor: fg,
          overlayColor: fg.withValues(alpha: 0.14),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return onFg;
            return isDark ? Colors.white70 : Colors.black54;
          }),
          trackColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return fg;
            return inactiveTrack;
          }),
          trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: fg,
            foregroundColor: onFg,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: fg),
        ),
        chipTheme: base.chipTheme.copyWith(
          selectedColor: fg,
          checkmarkColor: onFg,
          secondarySelectedColor: fg,
          labelStyle: WidgetStateTextStyle.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              color: selected
                  ? onFg
                  : (isDark ? Colors.white : const Color(0xFF141820)),
              fontWeight: FontWeight.w700,
            );
          }),
          secondaryLabelStyle: TextStyle(
            color: onFg,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      child: child,
    );
  }
}

class MusicArtwork extends StatefulWidget {
  final String? url;
  final double size;
  final double radius;
  final bool circular;
  final IconData fallbackIcon;
  final int? targetPx;

  const MusicArtwork({
    super.key,
    required this.url,
    this.size = 52,
    this.radius = 14,
    this.circular = false,
    this.fallbackIcon = Icons.music_note_rounded,
    this.targetPx,
  });

  @override
  State<MusicArtwork> createState() => _MusicArtworkState();
}

class _MusicArtworkState extends State<MusicArtwork> {
  bool _useFallback = false;

  @override
  void didUpdateWidget(covariant MusicArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.targetPx != widget.targetPx) {
      _useFallback = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final desiredPx = widget.targetPx ??
        (widget.size >= 160 ? 1200 : (widget.size >= 90 ? 544 : 240));
    final primaryUrl = artworkAt(widget.url, px: desiredPx);
    final fallbackUrl = youTubeThumbnailFallback(primaryUrl);
    final cleanUrl = (_useFallback && fallbackUrl != null) ? fallbackUrl : primaryUrl;
    final shapeRadius = widget.circular
        ? BorderRadius.circular(widget.size / 2)
        : BorderRadius.circular(widget.radius);

    final mono = musicMonoAccent(context);
    final softBg = musicMonoSoftBg(context);
    return ClipRRect(
      borderRadius: shapeRadius,
      child: Container(
        width: widget.size,
        height: widget.size,
        color: softBg,
        child: cleanUrl != null && cleanUrl.isNotEmpty
            ? Image.network(
                cleanUrl,
                width: widget.size,
                height: widget.size,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
                errorBuilder: (_, _, _) {
                  if (!_useFallback && fallbackUrl != null && fallbackUrl != cleanUrl) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _useFallback = true);
                    });
                  }
                  return Icon(
                    widget.fallbackIcon,
                    color: mono,
                    size: widget.size * 0.44,
                  );
                },
              )
            : Icon(
                widget.fallbackIcon,
                color: mono,
                size: widget.size * 0.44,
              ),
      ),
    );
  }
}

class MusicTrackTile extends ConsumerWidget {
  final MusicTrack track;
  final VoidCallback onTap;
  final bool showIndex;
  final int? index;
  final Widget? trailingExtra;
  final String? playlistContextId;
  final VoidCallback? onRemovedFromPlaylist;

  const MusicTrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.showIndex = false,
    this.index,
    this.trailingExtra,
    this.playlistContextId,
    this.onRemovedFromPlaylist,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = context.rx;
    final currentTrackId = ref.watch(
      musicPlayerProvider.select((s) => s.currentTrack?.id),
    );
    final isPlaying = ref.watch(
      musicPlayerProvider.select((s) => s.isPlaying),
    );
    final isLiked = ref.watch(
      musicPlayerProvider.select((s) => s.isLiked(track.id)),
    );
    final dlState = ref.watch(
      musicLibraryProvider.select((s) => s.activeDownloads[track.id]),
    );
    final isDownloaded = ref.watch(
      musicLibraryProvider.select(
        (s) => s.downloadedTracks.any((t) => t.id == track.id),
      ),
    );

    final isCurrent = currentTrackId == track.id;
    final mono = musicMonoAccent(context);
    final softBg = musicMonoSoftBg(context);

    return Material(
      color: isCurrent ? softBg : Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: () => showMusicTrackActionsSheet(
          context,
          ref,
          track,
          playlistContextId: playlistContextId,
          onRemovedFromPlaylist: onRemovedFromPlaylist,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              if (showIndex && index != null)
                SizedBox(
                  width: 30,
                  child: Center(
                    child: isCurrent
                        ? Icon(
                            isPlaying
                                ? Icons.graphic_eq_rounded
                                : Icons.pause_rounded,
                            color: mono,
                            size: 20,
                          )
                        : Text(
                            '${index! + 1}',
                            style: TextStyle(
                              fontFamily: AppTheme.monoFont,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: rx.textMuted,
                            ),
                          ),
                  ),
                )
              else
                Stack(
                  alignment: Alignment.center,
                  children: [
                    MusicArtwork(
                      url: track.thumbnailUrl,
                      size: 52,
                      radius: 14,
                    ),
                    if (isCurrent)
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          isPlaying
                              ? Icons.graphic_eq_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                  ],
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                        color: isCurrent ? mono : rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (track.isExplicit) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color: rx.textMuted.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'E',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                color: rx.textSecondary,
                              ),
                            ),
                          ),
                        ],
                        if (track.isLocal || isDownloaded) ...[
                          Icon(
                            Icons.offline_pin_rounded,
                            size: 13,
                            color: rx.success,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            track.durationSeconds > 0
                                ? '${track.artistText} · ${track.formattedDuration}'
                                : track.artistText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: rx.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (dlState != null && !dlState.isComplete && dlState.error == null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      value: dlState.progress,
                      strokeWidth: 2,
                      color: mono,
                    ),
                  ),
                ),
              ?trailingExtra,
              if (!track.isLocal)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(musicPlayerProvider.notifier).toggleLike(track),
                  icon: Icon(
                    isLiked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 19,
                    color: isLiked ? rx.danger : rx.textMuted,
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => showMusicTrackActionsSheet(
                  context,
                  ref,
                  track,
                  playlistContextId: playlistContextId,
                  onRemovedFromPlaylist: onRemovedFromPlaylist,
                ),
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 19,
                  color: rx.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showMusicTrackActionsSheet(
  BuildContext context,
  WidgetRef ref,
  MusicTrack track, {
  String? playlistContextId,
  VoidCallback? onRemovedFromPlaylist,
}) async {
  final rx = context.rx;
  final lib = ref.read(musicLibraryProvider);
  final isDownloaded = lib.downloadedTracks.any((t) => t.id == track.id);
  final artistId = track.artists.where((a) => a.browseId != null).firstOrNull?.browseId;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: rx.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: rx.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
            child: Row(
              children: [
                MusicArtwork(url: track.thumbnailUrl, size: 50, radius: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: rx.textPrimary,
                        ),
                      ),
                      Text(
                        track.artistText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: rx.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.playlist_play_rounded, color: musicMonoAccent(sheetCtx)),
            title: const Text('Play next'),
            onTap: () {
              Navigator.pop(sheetCtx);
              unawaited(ref.read(musicPlayerProvider.notifier).playNext(track));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Playing "${track.title}" next')),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.queue_music_rounded, color: musicMonoAccent(sheetCtx)),
            title: const Text('Add to queue'),
            onTap: () {
              Navigator.pop(sheetCtx);
              unawaited(ref.read(musicPlayerProvider.notifier).addToQueue(track));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Added "${track.title}" to queue')),
              );
            },
          ),
          if (!track.isLocal)
            ListTile(
              leading: Icon(Icons.radio_rounded, color: musicMonoAccent(sheetCtx)),
              title: const Text('Start radio'),
              onTap: () {
                Navigator.pop(sheetCtx);
                unawaited(ref.read(musicPlayerProvider.notifier).startRadio(track));
              },
            ),
          if (!track.isLocal)
            ListTile(
              leading: Icon(
                isDownloaded ? Icons.delete_outline_rounded : Icons.download_rounded,
                color: isDownloaded ? rx.danger : musicMonoAccent(sheetCtx),
              ),
              title: Text(isDownloaded ? 'Remove offline download' : 'Download offline'),
              onTap: () {
                Navigator.pop(sheetCtx);
                if (isDownloaded) {
                  unawaited(ref.read(musicLibraryProvider.notifier).deleteDownload(track.id));
                } else {
                  unawaited(ref.read(musicLibraryProvider.notifier).downloadTrack(track));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Downloading "${track.title}"...')),
                  );
                }
              },
            ),
          if (!track.isLocal && lib.isYtMusicSignedIn)
            ListTile(
              leading: Icon(Icons.playlist_add_rounded, color: musicMonoAccent(sheetCtx)),
              title: const Text('Add to playlist'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _showPickPlaylistSheet(context, ref, track);
              },
            ),
          if (playlistContextId != null && track.setVideoId != null)
            ListTile(
              leading: Icon(Icons.playlist_remove_rounded, color: rx.danger),
              title: const Text('Remove from this playlist'),
              onTap: () async {
                Navigator.pop(sheetCtx);
                await ref.read(innertubeClientProvider).removeFromPlaylist(
                      playlistContextId,
                      videoId: track.id,
                      setVideoId: track.setVideoId!,
                    );
                onRemovedFromPlaylist?.call();
              },
            ),
          if (artistId != null)
            ListTile(
              leading: Icon(Icons.person_rounded, color: rx.textSecondary),
              title: Text('Go to artist (${track.artistText})'),
              onTap: () {
                Navigator.pop(sheetCtx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MusicDetailScreen(
                      browseId: artistId,
                      initialTitle: track.artistText,
                    ),
                  ),
                );
              },
            ),
          if (track.albumId != null)
            ListTile(
              leading: Icon(Icons.album_rounded, color: rx.textSecondary),
              title: Text('Go to album (${track.album ?? "Album"})'),
              onTap: () {
                Navigator.pop(sheetCtx);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MusicDetailScreen(
                      browseId: track.albumId!,
                      initialTitle: track.album,
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
        ],
      ),
    ),
  );
}

Future<void> _showPickPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  MusicTrack track,
) async {
  final rx = context.rx;
  final playlists = ref.read(musicLibraryProvider).playlists;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: rx.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add to playlist',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: rx.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: musicMonoSoftBg(ctx),
                child: Icon(Icons.add_rounded, color: musicMonoAccent(ctx)),
              ),
              title: const Text('New playlist'),
              onTap: () async {
                Navigator.pop(ctx);
                await showCreatePlaylistDialog(context, ref, initialTrack: track);
              },
            ),
            if (playlists.isNotEmpty)
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (_, idx) {
                    final pl = playlists[idx];
                    final id = pl.browseId ?? pl.playlistId ?? pl.id;
                    return ListTile(
                      leading: MusicArtwork(url: pl.thumbnailUrl, size: 42, radius: 10),
                      title: Text(pl.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: pl.subtitle.isNotEmpty
                          ? Text(pl.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)
                          : null,
                      onTap: () async {
                        Navigator.pop(ctx);
                        try {
                          await ref
                              .read(musicLibraryProvider.notifier)
                              .addTrackToPlaylist(id, track);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Added to ${pl.title}')),
                            );
                          }
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Could not add: $e')),
                            );
                          }
                        }
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> showCreatePlaylistDialog(
  BuildContext context,
  WidgetRef ref, {
  MusicTrack? initialTrack,
}) async {
  final ctrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (dCtx) => AlertDialog(
      title: const Text('New YouTube Music Playlist'),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Playlist title'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dCtx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dCtx, true),
          child: const Text('Create'),
        ),
      ],
    ),
  );
  if (ok == true && ctrl.text.trim().isNotEmpty) {
    await ref.read(musicLibraryProvider.notifier).createPlaylist(
          ctrl.text.trim(),
          videoIds: initialTrack != null ? [initialTrack.id] : const [],
        );
  }
}
