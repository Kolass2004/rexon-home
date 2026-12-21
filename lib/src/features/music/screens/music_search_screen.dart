import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/music/screens/music_detail_screen.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';

class _SearchFilterOption {
  final String label;
  final String? params;

  const _SearchFilterOption(this.label, this.params);
}

const List<_SearchFilterOption> _kSearchFilters = [
  _SearchFilterOption('All', null),
  _SearchFilterOption('Songs', 'EgWKAQIIAWoMEAMQBBAJEAoQBRAV'),
  _SearchFilterOption('Albums', 'EgWKAQIYAWoMEAMQBBAJEAoQBRAV'),
  _SearchFilterOption('Artists', 'EgWKAQIgAWoMEAMQBBAJEAoQBRAV'),
  _SearchFilterOption('Playlists', 'EgeKAQQoADgBagwQAxAEEAkQChAFEBU%3D'),
  _SearchFilterOption('Videos', 'EgWKAQIQAWoMEAMQBBAJEAoQBRAV'),
];

class MusicSearchScreen extends ConsumerStatefulWidget {
  const MusicSearchScreen({super.key});

  @override
  ConsumerState<MusicSearchScreen> createState() => _MusicSearchScreenState();
}

class _MusicSearchScreenState extends ConsumerState<MusicSearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String? _selectedFilterParams;
  List<String> _suggestions = const [];
  List<MusicShelf> _results = const [];
  bool _searching = false;
  bool _hasSubmitted = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String val) {
    _debounce?.cancel();
    setState(() => _hasSubmitted = false);
    if (val.trim().isEmpty) {
      setState(() {
        _suggestions = const [];
        _results = const [];
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 260), () async {
      try {
        final s = await ref
            .read(innertubeClientProvider)
            .searchSuggestions(val.trim());
        if (mounted && _controller.text.trim() == val.trim()) {
          setState(() => _suggestions = s);
        }
      } catch (_) {}
    });
  }

  Future<void> _submitSearch(String query, {String? filterParams}) async {
    final q = query.trim();
    if (q.isEmpty) return;
    _debounce?.cancel();
    _controller.text = q;
    _controller.selection = TextSelection.collapsed(offset: q.length);
    setState(() {
      _hasSubmitted = true;
      _searching = true;
      _error = null;
      if (filterParams != null || _selectedFilterParams != null) {
        _selectedFilterParams = filterParams;
      }
    });
    unawaited(ref.read(musicLibraryProvider.notifier).addSearchHistory(q));
    try {
      final shelves = await ref
          .read(innertubeClientProvider)
          .search(q, filterParams: filterParams ?? _selectedFilterParams);
      if (mounted) {
        setState(() {
          _results = shelves;
          _searching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searching = false;
          _error = e.toString();
        });
      }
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
    final history = ref.watch(
      musicLibraryProvider.select((s) => s.searchHistory),
    );

    return MusicMonoThemeScope(
      child: Scaffold(
        backgroundColor: rx.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: rx.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: rx.border),
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(Icons.search_rounded, size: 20, color: rx.textMuted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              onChanged: _onChanged,
                              onSubmitted: (v) => _submitSearch(v),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: 'Songs, albums, artists...',
                                hintStyle: TextStyle(color: rx.textMuted, fontSize: 14.5),
                                isDense: true,
                              ),
                            ),
                          ),
                          if (_controller.text.isNotEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                _controller.clear();
                                _onChanged('');
                              },
                              icon: Icon(Icons.close_rounded, size: 18, color: rx.textMuted),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _kSearchFilters.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final opt = _kSearchFilters[idx];
                  final selected = _selectedFilterParams == opt.params;
                  final mono = musicMonoAccent(context);
                  final onMono = musicMonoOnAccent(context);
                  return FilterChip(
                    selectedColor: mono,
                    checkmarkColor: onMono,
                    backgroundColor: rx.surface,
                    label: Text(
                      opt.label,
                      style: TextStyle(
                        color: selected ? onMono : rx.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _selectedFilterParams = opt.params);
                      if (_controller.text.trim().isNotEmpty) {
                        unawaited(_submitSearch(
                          _controller.text,
                          filterParams: opt.params,
                        ));
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _searching
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Search failed: $_error',
                              style: TextStyle(color: rx.textSecondary),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : !_hasSubmitted
                          ? _buildSuggestionsAndHistory(rx, history)
                          : _results.isEmpty
                              ? Center(
                                  child: Text(
                                    'No matching results found.',
                                    style: TextStyle(color: rx.textSecondary),
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                                  itemCount: _results.length,
                                  itemBuilder: (_, sIdx) {
                                    final shelf = _results[sIdx];
                                    return Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
                                          child: Text(
                                            shelf.title,
                                            style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800,
                                              color: rx.textPrimary,
                                            ),
                                          ),
                                        ),
                                        OneUiCard(
                                          padding: const EdgeInsets.symmetric(vertical: 6),
                                          child: Column(
                                            children: shelf.items.map((item) {
                                              if (item.track != null) {
                                                return MusicTrackTile(
                                                  track: item.track!,
                                                  onTap: () => _openItem(item),
                                                );
                                              }
                                              return ListTile(
                                                leading: MusicArtwork(
                                                  url: item.thumbnailUrl,
                                                  size: 50,
                                                  radius: item.type == MusicShelfItemType.artist
                                                      ? 25
                                                      : 12,
                                                  circular:
                                                      item.type == MusicShelfItemType.artist,
                                                ),
                                                title: Text(
                                                  item.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                                ),
                                                subtitle: Text(
                                                  item.subtitle,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                trailing: Icon(
                                                  Icons.chevron_right_rounded,
                                                  color: rx.textMuted,
                                                ),
                                                onTap: () => _openItem(item),
                                              );
                                            }).toList(),
                                          ),
                                        ),
                                      ],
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

  Widget _buildSuggestionsAndHistory(RexonColors rx, List<String> history) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        if (_suggestions.isNotEmpty) ...[
          OneUiCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: _suggestions
                  .map((s) => ListTile(
                        leading: Icon(
                          Icons.search_rounded,
                          color: musicMonoAccent(context),
                          size: 20,
                        ),
                        title: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          icon: Icon(Icons.north_west_rounded, size: 18, color: rx.textMuted),
                          onPressed: () {
                            _controller.text = s;
                            _onChanged(s);
                          },
                        ),
                        onTap: () => _submitSearch(s),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 14),
        ],
        if (history.isNotEmpty) ...[
          Row(
            children: [
              Text(
                'Recent searches',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: rx.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    ref.read(musicLibraryProvider.notifier).clearSearchHistory(),
                child: const Text('Clear'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          OneUiCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: history
                  .map((h) => ListTile(
                        leading: Icon(Icons.history_rounded, color: rx.textMuted, size: 20),
                        title: Text(h, maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: () => _submitSearch(h),
                      ))
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }
}
