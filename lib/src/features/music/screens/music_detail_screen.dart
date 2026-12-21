import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

class MusicDetailScreen extends ConsumerStatefulWidget {
  final String browseId;
  final String? params;
  final String? initialTitle;
  final String? initialThumb;

  /// Optional pre-populated tracks for local/offline synthetic views (Liked / Downloads / Local).
  final List<MusicTrack>? presetTracks;

  const MusicDetailScreen({
    super.key,
    required this.browseId,
    this.params,
    this.initialTitle,
    this.initialThumb,
    this.presetTracks,
  });

  @override
  ConsumerState<MusicDetailScreen> createState() => _MusicDetailScreenState();
}

class _MusicDetailScreenState extends ConsumerState<MusicDetailScreen> {
  MusicBrowseDetail? _detail;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.presetTracks != null) {
      setState(() {
        _detail = MusicBrowseDetail(
          browseId: widget.browseId,
          title: widget.initialTitle ?? 'Collection',
          subtitle: '${widget.presetTracks!.length} tracks',
          thumbnailUrl:
              widget.initialThumb ?? widget.presetTracks!.firstOrNull?.thumbnailUrl,
          type: MusicBrowseType.playlist,
          tracks: widget.presetTracks!,
        );
        _loading = false;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref
          .read(innertubeClientProvider)
          .browse(widget.browseId, params: widget.params);
      if (mounted) {
        setState(() {
          _detail = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _loadMore() async {
    final token = _detail?.continuation;
    if (token == null || token.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = await ref
          .read(innertubeClientProvider)
          .browseTracksContinuation(token);
      if (mounted && _detail != null) {
        setState(() {
          _detail = _detail!.copyWith(
            tracks: [..._detail!.tracks, ...next.tracks],
            continuation: next.continuation,
            clearContinuation: next.continuation == null,
          );
          _loadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _playAll({bool shuffle = false}) {
    final tracks = _detail?.tracks ?? const [];
    if (tracks.isEmpty) return;
    final list = List<MusicTrack>.from(tracks);
    if (shuffle) list.shuffle();
    unawaited(
      ref.read(musicPlayerProvider.notifier).playTrack(
            list.first,
            queue: list,
            index: 0,
            loadAutoplayIfSingle: false,
          ),
    );
  }

  Future<void> _downloadAll() async {
    final tracks = _detail?.tracks ?? const [];
    if (tracks.isEmpty) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Queueing ${tracks.length} tracks for offline playback')),
    );
    for (final t in tracks) {
      if (!t.isLocal) {
        unawaited(ref.read(musicLibraryProvider.notifier).downloadTrack(t));
      }
    }
  }

  Future<void> _toggleSaveOrSubscribe() async {
    final d = _detail;
    if (d == null) return;
    final yt = ref.read(innertubeClientProvider);
    if (!yt.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in to YouTube Music first')),
      );
      return;
    }
    try {
      if (d.type == MusicBrowseType.artist && d.channelId != null) {
        final nextSub = !d.isSubscribed;
        setState(() => _detail = d.copyWith(isSubscribed: nextSub));
        await yt.setSubscribed(d.channelId!, nextSub);
      } else if (d.playlistId != null) {
        final nextSaved = !d.isSaved;
        setState(() => _detail = d.copyWith(isSaved: nextSaved));
        await yt.ratePlaylist(d.playlistId!, nextSaved);
      }
      unawaited(ref.read(musicLibraryProvider.notifier).loadLibrary());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Action failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final detail = _detail;
    final title = detail?.title ?? widget.initialTitle ?? 'Music';
    final thumb = detail?.thumbnailUrl ?? widget.initialThumb;
    final isArtist = detail?.type == MusicBrowseType.artist;

    return MusicMonoThemeScope(
      child: Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        elevation: 0,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (detail != null && detail.tracks.isNotEmpty)
            IconButton(
              tooltip: 'Download all offline',
              onPressed: _downloadAll,
              icon: const Icon(Icons.download_rounded),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, style: TextStyle(color: rx.textSecondary)),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  children: [
                    // One UI Hero Card
                    OneUiCard(
                      padding: const EdgeInsets.all(20),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [rx.briefStart, rx.briefEnd],
                      ),
                      child: Column(
                        children: [
                          MusicArtwork(
                            url: thumb,
                            size: 168,
                            radius: isArtist ? 84 : 24,
                            circular: isArtist,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: rx.textPrimary,
                            ),
                          ),
                          if (detail != null && detail.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              detail.subtitle,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: rx.textSecondary,
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: detail?.tracks.isNotEmpty == true
                                      ? () => _playAll(shuffle: false)
                                      : null,
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Play'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: detail?.tracks.isNotEmpty == true
                                      ? () => _playAll(shuffle: true)
                                      : null,
                                  icon: const Icon(Icons.shuffle_rounded),
                                  label: const Text('Shuffle'),
                                ),
                              ),
                            ],
                          ),
                          if (widget.presetTracks == null &&
                              (detail?.channelId != null ||
                                  detail?.playlistId != null)) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: _toggleSaveOrSubscribe,
                                icon: Icon(
                                  isArtist
                                      ? (detail!.isSubscribed
                                          ? Icons.notifications_active_rounded
                                          : Icons.person_add_alt_rounded)
                                      : (detail!.isSaved
                                          ? Icons.library_add_check_rounded
                                          : Icons.library_add_rounded),
                                  size: 18,
                                ),
                                label: Text(
                                  isArtist
                                      ? (detail.isSubscribed
                                          ? 'Subscribed'
                                          : 'Subscribe')
                                      : (detail.isSaved
                                          ? 'Saved in Library'
                                          : 'Save to Library'),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    if (detail != null && detail.tracks.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(left: 4, bottom: 8),
                        child: Text(
                          'Tracks (${detail.tracks.length})',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: rx.textPrimary,
                          ),
                        ),
                      ),
                      OneUiCard(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            for (var i = 0; i < detail.tracks.length; i++)
                              MusicTrackTile(
                                track: detail.tracks[i],
                                showIndex: !isArtist,
                                index: i,
                                playlistContextId: detail.playlistId,
                                onRemovedFromPlaylist: _load,
                                onTap: () => ref
                                    .read(musicPlayerProvider.notifier)
                                    .playTrack(
                                      detail.tracks[i],
                                      queue: detail.tracks,
                                      index: i,
                                      loadAutoplayIfSingle: false,
                                    ),
                              ),
                            if (detail.continuation != null)
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: TextButton(
                                  onPressed: _loadingMore ? null : _loadMore,
                                  child: _loadingMore
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : const Text('Load more tracks'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],

                    if (detail != null)
                      ...detail.shelves.map(
                        (shelf) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 20),
                            Padding(
                              padding: const EdgeInsets.only(left: 4, bottom: 10),
                              child: Text(
                                shelf.title,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: rx.textPrimary,
                                ),
                              ),
                            ),
                            SizedBox(
                              height: 196,
                              child: ListView.separated(
                                scrollDirection: Axis.horizontal,
                                itemCount: shelf.items.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(width: 12),
                                itemBuilder: (_, idx) {
                                  final item = shelf.items[idx];
                                  return SizedBox(
                                    width: 136,
                                    child: GestureDetector(
                                      onTap: () {
                                        if (item.track != null) {
                                          unawaited(ref
                                              .read(musicPlayerProvider.notifier)
                                              .playTrack(item.track!));
                                        } else if (item.browseId != null ||
                                            item.playlistId != null) {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => MusicDetailScreen(
                                                browseId:
                                                    item.browseId ?? item.playlistId!,
                                                params: item.params,
                                                initialTitle: item.title,
                                                initialThumb: item.thumbnailUrl,
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          MusicArtwork(
                                            url: item.thumbnailUrl,
                                            size: 136,
                                            radius: item.type ==
                                                    MusicShelfItemType.artist
                                                ? 68
                                                : 20,
                                            circular: item.type ==
                                                MusicShelfItemType.artist,
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            item.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: rx.textPrimary,
                                            ),
                                          ),
                                          if (item.subtitle.isNotEmpty)
                                            Text(
                                              item.subtitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: rx.textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
      ),
    );
  }
}
