import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/music_detail_screen.dart';
import 'package:rexon_home/src/features/music/screens/music_search_screen.dart';
import 'package:rexon_home/src/features/music/screens/music_settings_equalizer_screen.dart';
import 'package:rexon_home/src/features/music/screens/yt_music_login_screen.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

enum _MusicSection { home, explore, library, history }

class MusicTabScreen extends ConsumerStatefulWidget {
  const MusicTabScreen({super.key});

  @override
  ConsumerState<MusicTabScreen> createState() => _MusicTabScreenState();
}

class _MusicTabScreenState extends ConsumerState<MusicTabScreen> {
  _MusicSection _section = _MusicSection.home;
  String _historyFilter = '';
  final ScrollController _homeScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _homeScrollController.addListener(_maybeAutoLoadMoreHome);
  }

  @override
  void dispose() {
    _homeScrollController.removeListener(_maybeAutoLoadMoreHome);
    _homeScrollController.dispose();
    super.dispose();
  }

  void _maybeAutoLoadMoreHome() {
    if (!mounted || !_homeScrollController.hasClients) return;
    final lib = ref.read(musicLibraryProvider);
    if (lib.homeContinuation == null ||
        lib.homeLoading ||
        lib.homeLoadingMore) {
      return;
    }
    final pos = _homeScrollController.position;
    if (pos.extentAfter < 600) {
      unawaited(ref.read(musicLibraryProvider.notifier).loadMoreHome());
    }
  }

  void _openItem(MusicShelfItem item) {
    if (item.track != null) {
      unawaited(ref.read(musicPlayerProvider.notifier).playTrack(item.track!));
      return;
    }
    final targetId = item.browseId ?? item.playlistId;
    if (targetId == null || targetId.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MusicDetailScreen(
          browseId: targetId,
          params: item.params,
          initialTitle: item.title,
          initialThumb: item.thumbnailUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final lib = ref.watch(musicLibraryProvider);
    final currentTrack =
        ref.watch(musicPlayerProvider.select((s) => s.currentTrack));
    final eqEnabled =
        ref.watch(musicPlayerProvider.select((s) => s.settings.eqEnabled));
    final account = lib.activeAccount;
    final hasArtAppBar = currentTrack != null &&
        (currentTrack.highResThumbnailUrl ?? '').isNotEmpty;
    final topPad = MediaQuery.of(context).padding.top;
    final artUrl = currentTrack != null
        ? artworkAt(currentTrack.highResThumbnailUrl, px: 544)
        : null;
    final titleColor = hasArtAppBar ? Colors.white : rx.textPrimary;
    final mono = musicMonoAccent(context);

    return MusicMonoThemeScope(
      child: Scaffold(
      backgroundColor: rx.bg,
      body: Column(
        children: [
          // Blurred currently playing album-art AppBar
          Stack(
            children: [
              if (hasArtAppBar && artUrl != null)
                Positioned.fill(
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 420),
                          child: Transform.scale(
                            key: ValueKey(artUrl),
                            scale: 1.28,
                            child: ImageFiltered(
                              imageFilter: ImageFilter.blur(
                                sigmaX: 34,
                                sigmaY: 34,
                              ),
                              child: Image.network(
                                artUrl,
                                fit: BoxFit.cover,
                                width: double.infinity,
                                height: double.infinity,
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            ),
                          ),
                        ),
                        // Scrim for sharp header legibility + soft fade into page bg
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.72, 1.0],
                              colors: [
                                Colors.black.withValues(alpha: 0.42),
                                Colors.black.withValues(alpha: 0.28),
                                rx.bg,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.only(top: topPad),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                      child: Row(
                        children: [
                          Text(
                            'Music',
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              color: titleColor,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Search music',
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const MusicSearchScreen(),
                              ),
                            ),
                            icon: Icon(
                              Icons.search_rounded,
                              size: 25,
                              color: titleColor,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Equalizer & audio settings',
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const MusicSettingsEqualizerScreen(),
                              ),
                            ),
                            icon: Icon(
                              Icons.equalizer_rounded,
                              size: 24,
                              color: eqEnabled
                                  ? (hasArtAppBar ? Colors.white : mono)
                                  : titleColor.withValues(
                                      alpha: hasArtAppBar ? 0.85 : 1.0,
                                    ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          GestureDetector(
                            onTap: () => showMusicAccountSheet(context, ref),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: hasArtAppBar
                                      ? Colors.white.withValues(alpha: 0.72)
                                      : (account != null ? mono : rx.border),
                                  width: 1.5,
                                ),
                              ),
                              child: MusicArtwork(
                                url: account?.avatarUrl,
                                size: 32,
                                circular: true,
                                fallbackIcon: Icons.person_outline_rounded,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Segmented Section Pills (frosted glass when album art is active)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: BackdropFilter(
                          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: hasArtAppBar
                                  ? Colors.white.withValues(alpha: 0.22)
                                  : rx.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: hasArtAppBar
                                    ? Colors.white.withValues(alpha: 0.34)
                                    : rx.border,
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                _SectionPill(
                                  label: 'Home',
                                  icon: Icons.home_rounded,
                                  selected: _section == _MusicSection.home,
                                  onDarkFrost: hasArtAppBar,
                                  onTap: () => setState(
                                      () => _section = _MusicSection.home),
                                ),
                                _SectionPill(
                                  label: 'Explore',
                                  icon: Icons.explore_rounded,
                                  selected: _section == _MusicSection.explore,
                                  onDarkFrost: hasArtAppBar,
                                  onTap: () => setState(
                                      () => _section = _MusicSection.explore),
                                ),
                                _SectionPill(
                                  label: 'Library',
                                  icon: Icons.library_music_rounded,
                                  selected: _section == _MusicSection.library,
                                  onDarkFrost: hasArtAppBar,
                                  onTap: () => setState(
                                      () => _section = _MusicSection.library),
                                ),
                                _SectionPill(
                                  label: 'History',
                                  icon: Icons.history_rounded,
                                  selected: _section == _MusicSection.history,
                                  onDarkFrost: hasArtAppBar,
                                  onTap: () => setState(
                                      () => _section = _MusicSection.history),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          Expanded(
            child: switch (_section) {
              _MusicSection.home => _buildHomeTab(rx, lib),
              _MusicSection.explore => _buildExploreTab(rx, lib),
              _MusicSection.library => _buildLibraryTab(rx, lib),
              _MusicSection.history => _MusicHistoryTab(
                  filter: _historyFilter,
                  onFilterChanged: (v) => setState(() => _historyFilter = v),
                ),
            },
          ),
        ],
      ),
      ),
    );
  }

  // ── HOME TAB ───────────────────────────────────────────────────────────────

  Widget _buildHomeTab(RexonColors rx, MusicLibraryState lib) {
    final bottomPad = ref.watch(musicPlayerProvider.select((s) => s.hasTrack))
        ? 110.0
        : 28.0;

    if (lib.homeContinuation != null &&
        !lib.homeLoading &&
        !lib.homeLoadingMore &&
        lib.homeShelves.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_homeScrollController.hasClients) return;
        if (_homeScrollController.position.extentAfter < 600) {
          _maybeAutoLoadMoreHome();
        }
      });
    }

    return RefreshIndicator(
      onRefresh: () => ref
          .read(musicLibraryProvider.notifier)
          .loadHome(chipParams: lib.selectedChipParams),
      child: ListView(
        controller: _homeScrollController,
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        children: [
          if (!lib.isYtMusicSignedIn)
            OneUiCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              gradient: LinearGradient(
                colors: [rx.briefStart, rx.briefMid],
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => const YtMusicLoginScreen(),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: musicMonoAccent(context),
                    child: Icon(
                      Icons.music_note_rounded,
                      color: musicMonoOnAccent(context),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Connect YouTube Music',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                            color: rx.textPrimary,
                          ),
                        ),
                        Text(
                          'Unlock your Speed Dial, Liked Music & playlists',
                          style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: musicMonoAccent(context)),
                ],
              ),
            ),

          if (lib.chips.isNotEmpty) ...[
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: lib.chips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final chip = lib.chips[idx];
                  final isSelected = lib.selectedChipParams == chip.params &&
                      lib.selectedChipParams != null;
                  final mono = musicMonoAccent(context);
                  final onMono = musicMonoOnAccent(context);
                  return FilterChip(
                    selectedColor: mono,
                    checkmarkColor: onMono,
                    backgroundColor: rx.surface,
                    side: BorderSide(
                      color: isSelected ? mono : rx.border,
                      width: 0.7,
                    ),
                    label: Text(
                      chip.title,
                      style: TextStyle(
                        color: isSelected ? onMono : rx.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: isSelected,
                    onSelected: (_) {
                      final nextParams = isSelected ? null : chip.params;
                      unawaited(ref
                          .read(musicLibraryProvider.notifier)
                          .loadHome(chipParams: nextParams));
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],

          if (lib.homeLoading && lib.homeShelves.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (lib.homeError != null && lib.homeShelves.isEmpty)
            OneUiCard(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  Icon(Icons.wifi_off_rounded, size: 36, color: rx.textMuted),
                  const SizedBox(height: 10),
                  Text(
                    'Unable to load YouTube Music feed',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    lib.homeError!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: rx.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () =>
                        ref.read(musicLibraryProvider.notifier).loadHome(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            )
          else ...[
            for (final shelf in lib.homeShelves) ...[
              _ShelfHeader(shelf: shelf, onOpenDetail: () {
                if (shelf.browseId != null) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MusicDetailScreen(
                        browseId: shelf.browseId!,
                        params: shelf.params,
                        initialTitle: shelf.title,
                      ),
                    ),
                  );
                }
              }),
              if (shelf.isQuickPicks ||
                  shelf.items.every((i) => i.track != null))
                OneUiCard(
                  margin: const EdgeInsets.only(bottom: 20),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      for (var i = 0; i < shelf.items.take(6).length; i++)
                        if (shelf.items[i].track != null)
                          MusicTrackTile(
                            track: shelf.items[i].track!,
                            onTap: () {
                              final tracks = shelf.items
                                  .map((e) => e.track)
                                  .whereType<MusicTrack>()
                                  .toList();
                              unawaited(ref
                                  .read(musicPlayerProvider.notifier)
                                  .playTrack(
                                    shelf.items[i].track!,
                                    queue: tracks,
                                    index: i,
                                    loadAutoplayIfSingle: false,
                                  ));
                            },
                          ),
                    ],
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: SizedBox(
                    height: 196,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: shelf.items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, idx) {
                        final item = shelf.items[idx];
                        return SizedBox(
                          width: 138,
                          child: GestureDetector(
                            onTap: () => _openItem(item),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MusicArtwork(
                                  url: item.thumbnailUrl,
                                  size: 138,
                                  radius: item.type == MusicShelfItemType.artist
                                      ? 69
                                      : 20,
                                  circular:
                                      item.type == MusicShelfItemType.artist,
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
                ),
            ],
            if (lib.homeLoadingMore)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  // ── EXPLORE TAB ────────────────────────────────────────────────────────────

  Widget _buildExploreTab(RexonColors rx, MusicLibraryState lib) {
    final bottomPad = ref.watch(musicPlayerProvider.select((s) => s.hasTrack))
        ? 110.0
        : 28.0;

    return RefreshIndicator(
      onRefresh: () => ref.read(musicLibraryProvider.notifier).loadExplore(),
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        children: [
          if (lib.exploreLoading && lib.exploreFeed.shelves.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 64),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (lib.exploreFeed.moodsAndGenres.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
              child: Text(
                'Moods & Genres',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: rx.textPrimary,
                ),
              ),
            ),
            GridView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 11,
                crossAxisSpacing: 11,
                childAspectRatio: 1.72,
              ),
              itemCount: lib.exploreFeed.moodsAndGenres.length,
              itemBuilder: (_, idx) {
                final tile = lib.exploreFeed.moodsAndGenres[idx];
                return _MoodGenreImageCard(
                  tile: tile,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MusicDetailScreen(
                        browseId: tile.browseId,
                        params: tile.params,
                        initialTitle: tile.title,
                        initialThumb: tile.thumbnailUrl,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 22),
          ],
          for (final shelf in lib.exploreFeed.shelves) ...[
            _ShelfHeader(shelf: shelf),
            SizedBox(
              height: 204,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shelf.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, idx) {
                  final item = shelf.items[idx];
                  return SizedBox(
                    width: 148,
                    child: GestureDetector(
                      onTap: () => _openItem(item),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              MusicArtwork(
                                url: item.thumbnailUrl,
                                size: 148,
                                radius: 20,
                              ),
                              Positioned(
                                right: 8,
                                bottom: 8,
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.54),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    item.track != null
                                        ? Icons.play_arrow_rounded
                                        : Icons.album_rounded,
                                    color: Colors.white,
                                    size: 17,
                                  ),
                                ),
                              ),
                            ],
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
            const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }

  // ── LIBRARY TAB ────────────────────────────────────────────────────────────

  Widget _buildLibraryTab(RexonColors rx, MusicLibraryState lib) {
    final bottomPad = ref.watch(musicPlayerProvider.select((s) => s.hasTrack))
        ? 110.0
        : 28.0;

    return RefreshIndicator(
      onRefresh: () async {
        await ref.read(musicLibraryProvider.notifier).loadLibrary();
        await ref.read(musicLibraryProvider.notifier).scanDownloads();
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPad),
        children: [
          // Quick Library Collections Grid
          Row(
            children: [
              Expanded(
                child: _LibraryHeroTile(
                  icon: Icons.favorite_rounded,
                  color: rx.danger,
                  title: 'Liked Songs',
                  subtitle: '${lib.likedSongs.length} tracks',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MusicDetailScreen(
                        browseId: 'LM',
                        initialTitle: 'Liked Songs',
                        presetTracks: lib.likedSongs,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _LibraryHeroTile(
                  icon: Icons.offline_pin_rounded,
                  color: rx.success,
                  title: 'Downloads',
                  subtitle: '${lib.downloadedTracks.length} saved',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MusicDetailScreen(
                        browseId: 'downloads',
                        initialTitle: 'Offline Downloads',
                        presetTracks: lib.downloadedTracks,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OneUiCard(
            padding: const EdgeInsets.all(14),
            onTap: () async {
              await ref.read(musicLibraryProvider.notifier).scanLocalAudio();
              final local = ref.read(musicLibraryProvider).localTracks;
              if (!mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MusicDetailScreen(
                    browseId: 'local_device',
                    initialTitle: 'On Device Audio',
                    presetTracks: local,
                  ),
                ),
              );
            },
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: musicMonoSoftBg(context),
                  child: Icon(
                    Icons.folder_open_rounded,
                    color: musicMonoAccent(context),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Device Music Folder',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: rx.textPrimary,
                        ),
                      ),
                      Text(
                        lib.localTracks.isEmpty
                            ? 'Tap to scan local MP3 / FLAC / M4A files'
                            : '${lib.localTracks.length} local tracks found',
                        style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: rx.textMuted),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Playlists Header
          Row(
            children: [
              Text(
                'Playlists',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: rx.textPrimary,
                ),
              ),
              const Spacer(),
              if (lib.isYtMusicSignedIn)
                TextButton.icon(
                  onPressed: () => showCreatePlaylistDialog(context, ref),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New Playlist'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (!lib.isYtMusicSignedIn)
            OneUiCard(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Sign in to YouTube Music to view and manage your cloud playlists, saved albums, and subscribed artists.',
                style: TextStyle(color: rx.textSecondary, fontSize: 13),
              ),
            )
          else if (lib.libraryLoading && lib.playlists.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (lib.playlists.isNotEmpty)
              OneUiCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: lib.playlists.map((pl) {
                    return ListTile(
                      leading: MusicArtwork(
                        url: pl.thumbnailUrl,
                        size: 50,
                        radius: 12,
                      ),
                      title: Text(
                        pl.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        pl.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Icon(Icons.chevron_right_rounded, color: rx.textMuted),
                      onTap: () => _openItem(pl),
                    );
                  }).toList(),
                ),
              ),
            if (lib.albums.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'Saved Albums',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: rx.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              OneUiCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: lib.albums.map((alb) {
                    return ListTile(
                      leading: MusicArtwork(
                        url: alb.thumbnailUrl,
                        size: 50,
                        radius: 12,
                      ),
                      title: Text(
                        alb.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        alb.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _openItem(alb),
                    );
                  }).toList(),
                ),
              ),
            ],
            if (lib.artists.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'Artists',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: rx.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              OneUiCard(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: lib.artists.map((art) {
                    return ListTile(
                      leading: MusicArtwork(
                        url: art.thumbnailUrl,
                        size: 48,
                        circular: true,
                      ),
                      title: Text(
                        art.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: art.subtitle.isNotEmpty
                          ? Text(
                              art.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : null,
                      onTap: () => _openItem(art),
                    );
                  }).toList(),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  // ── HISTORY / REPLAY TAB ───────────────────────────────────────────────────
}

class _MusicHistoryTab extends ConsumerWidget {
  final String filter;
  final ValueChanged<String> onFilterChanged;

  const _MusicHistoryTab({
    required this.filter,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rx = context.rx;
    final mono = musicMonoAccent(context);
    final softBg = musicMonoSoftBg(context);
    final history = ref.watch(musicPlayerProvider.select((s) => s.history));
    final hasTrack = ref.watch(musicPlayerProvider.select((s) => s.hasTrack));
    final ytHistory = ref.watch(musicLibraryProvider.select((s) => s.ytHistory));
    final bottomPad = hasTrack ? 110.0 : 28.0;

    final q = filter.toLowerCase();
    final filtered = q.isEmpty
        ? history
        : history
            .where((e) =>
                e.track.title.toLowerCase().contains(q) ||
                e.track.artistText.toLowerCase().contains(q))
            .toList(growable: false);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: rx.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: rx.border),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(Icons.search_rounded, size: 19, color: rx.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          onChanged: onFilterChanged,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Filter listening history...',
                            hintStyle: TextStyle(color: rx.textMuted, fontSize: 13.5),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      'Recently Played (${filtered.length})',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: rx.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    if (history.isNotEmpty)
                      TextButton(
                        onPressed: () =>
                            ref.read(musicPlayerProvider.notifier).clearHistory(),
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (filtered.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverToBoxAdapter(
              child: OneUiCard(
                padding: const EdgeInsets.all(22),
                child: Center(
                  child: Text(
                    'Tracks you play appear here with replay counts.',
                    style: TextStyle(color: rx.textSecondary),
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: filtered.length,
              itemBuilder: (_, idx) {
                final entry = filtered[idx];
                return RepaintBoundary(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: rx.surface,
                        borderRadius: BorderRadius.vertical(
                          top: idx == 0
                              ? const Radius.circular(22)
                              : Radius.zero,
                          bottom: idx == filtered.length - 1
                              ? const Radius.circular(22)
                              : Radius.zero,
                        ),
                      ),
                      child: MusicTrackTile(
                        track: entry.track,
                        trailingExtra: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: softBg,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${entry.playCount}x',
                            style: TextStyle(
                              fontFamily: AppTheme.monoFont,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: mono,
                            ),
                          ),
                        ),
                        onTap: () => ref
                            .read(musicPlayerProvider.notifier)
                            .playTrack(entry.track),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        if (ytHistory.isNotEmpty) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                'YouTube Music Account History',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: rx.textPrimary,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: ytHistory.length,
              itemBuilder: (_, i) {
                return RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: rx.surface,
                      borderRadius: BorderRadius.vertical(
                        top: i == 0 ? const Radius.circular(22) : Radius.zero,
                        bottom: i == ytHistory.length - 1
                            ? const Radius.circular(22)
                            : Radius.zero,
                      ),
                    ),
                    child: MusicTrackTile(
                      track: ytHistory[i],
                      onTap: () => ref
                          .read(musicPlayerProvider.notifier)
                          .playTrack(
                            ytHistory[i],
                            queue: ytHistory,
                            index: i,
                            loadAutoplayIfSingle: false,
                          ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
        SliverPadding(padding: EdgeInsets.only(bottom: bottomPad)),
      ],
    );
  }
}

class _SectionPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool onDarkFrost;
  final VoidCallback onTap;

  const _SectionPill({
    required this.label,
    required this.icon,
    required this.selected,
    this.onDarkFrost = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final mono = musicMonoAccent(context);
    final onMono = musicMonoOnAccent(context);
    final selectedBg = onDarkFrost ? Colors.white : mono;
    final selectedFg = onDarkFrost ? const Color(0xFF111827) : onMono;
    final unselectedFg = onDarkFrost
        ? Colors.white.withValues(alpha: 0.92)
        : rx.textSecondary;

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? selectedBg : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? selectedFg : unselectedFg,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? selectedFg : unselectedFg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfHeader extends StatelessWidget {
  final MusicShelf shelf;
  final VoidCallback? onOpenDetail;

  const _ShelfHeader({required this.shelf, this.onOpenDetail});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (shelf.strapline != null && shelf.strapline!.isNotEmpty)
                  Text(
                    shelf.strapline!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: rx.textSecondary,
                    ),
                  ),
                Text(
                  shelf.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: rx.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (shelf.browseId != null && onOpenDetail != null)
            TextButton(
              onPressed: onOpenDetail,
              child: const Text('See all'),
            ),
        ],
      ),
    );
  }
}

class _MoodGenreImageCard extends StatelessWidget {
  final MoodGenreTile tile;
  final VoidCallback onTap;

  const _MoodGenreImageCard({
    required this.tile,
    required this.onTap,
  });

  Color _baseColor() {
    if (tile.stripeColor != 0 && tile.stripeColor != 0xFF3E8BFF) {
      return Color(tile.stripeColor).withValues(alpha: 1.0);
    }
    const palette = [
      Color(0xFFCC6A55),
      Color(0xFFC07A92),
      Color(0xFF9C8AC0),
      Color(0xFF8090C8),
      Color(0xFFD0A060),
      Color(0xFF6A88B0),
      Color(0xFF5A9A84),
      Color(0xFFAA7258),
    ];
    return palette[tile.title.hashCode.abs() % palette.length];
  }

  /// BitChord's duotone matrix mapping luminance `[shadow -> highlight]` from the mood hue.
  ColorFilter _duotoneFilter(Color base) {
    final shadow = Color.lerp(base, Colors.black, 0.68)!;
    final highlight = Color.lerp(base, Colors.white, 0.32)!;
    List<double> ch(double from, double to) {
      final span = to - from;
      return [span * 0.299, span * 0.587, span * 0.114, 0.0, from * 255.0];
    }
    return ColorFilter.matrix([
      ...ch(shadow.r, highlight.r),
      ...ch(shadow.g, highlight.g),
      ...ch(shadow.b, highlight.b),
      0, 0, 0, 1, 0,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final base = _baseColor();
    final stripe = Color.lerp(base, Colors.black, 0.10)!;
    final thumb = tile.thumbnailUrl;

    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Container(
          color: stripe,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Right 86% holds the category's real artwork with duotone tint (matches BitChord)
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                left: 16,
                child: ColorFiltered(
                  colorFilter: _duotoneFilter(base),
                  child: (thumb != null && thumb.isNotEmpty)
                      ? Image.network(
                          thumb,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [stripe, Color.lerp(base, Colors.black, 0.55)!],
                              ),
                            ),
                          ),
                        )
                      : Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.lerp(base, Colors.white, 0.12)!,
                                Color.lerp(base, Colors.black, 0.45)!,
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              // Subtle top scrim keeps white title readable over light mood shades
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.65],
                    colors: [
                      Colors.black.withValues(alpha: 0.34),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
              // Left solid stripe accent
              Align(
                alignment: Alignment.centerLeft,
                child: Container(width: 16, color: stripe),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 12, 10),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    tile.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      height: 1.18,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                          color: Color(0x55000000),
                          blurRadius: 6,
                          offset: Offset(0, 1),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LibraryHeroTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _LibraryHeroTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: rx.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
