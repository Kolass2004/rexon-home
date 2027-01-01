import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

class BlogsState {
  final List<BlogPostItem> posts;
  final bool isLoading;
  final String? error;
  final String query;
  final String selectedTag;

  const BlogsState({
    this.posts = const [],
    this.isLoading = false,
    this.error,
    this.query = '',
    this.selectedTag = 'ALL',
  });

  List<String> get availableTopics {
    final counts = <String, int>{};
    for (final p in posts) {
      for (final tag in p.tags) {
        final key = tag.toUpperCase();
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ['ALL', ...sorted.take(8).map((e) => e.key)];
  }

  List<BlogPostItem> get filteredPosts {
    final q = query.trim().toLowerCase();
    return posts.where((p) {
      if (selectedTag != 'ALL') {
        final matchesTag =
            p.tags.any((t) => t.toUpperCase() == selectedTag) ||
                p.category.contains(selectedTag);
        if (!matchesTag) return false;
      }
      if (q.isNotEmpty) {
        final hit = p.title.toLowerCase().contains(q) ||
            p.excerpt.toLowerCase().contains(q) ||
            p.category.toLowerCase().contains(q) ||
            p.tags.any((t) => t.toLowerCase().contains(q));
        if (!hit) return false;
      }
      return true;
    }).toList();
  }

  BlogsState copyWith({
    List<BlogPostItem>? posts,
    bool? isLoading,
    String? error,
    bool clearError = false,
    String? query,
    String? selectedTag,
  }) {
    return BlogsState(
      posts: posts ?? this.posts,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      query: query ?? this.query,
      selectedTag: selectedTag ?? this.selectedTag,
    );
  }
}

class BlogsNotifier extends StateNotifier<BlogsState> {
  static const _apiUrl = 'https://www.rexonspace.in/api/blogs?published=true';
  static const _storage = FlutterSecureStorage();
  static const _cacheKey = 'rexon_home_blogs_cache_v1';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 12),
  ));

  bool _seededSync = false;
  Future<void>? _inFlightFetch;

  BlogsNotifier() : super(const BlogsState()) {
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    await _loadCache();
    await fetchBlogs();
  }

  Future<void> _loadCache() async {
    try {
      final raw = await _storage.read(key: _cacheKey);
      if (!mounted || raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final cached = decoded
          .whereType<Map<String, dynamic>>()
          .map(BlogPostItem.fromJson)
          .toList();
      if (cached.isNotEmpty && mounted) {
        state = state.copyWith(posts: cached);
        unawaited(_prefetchCovers(cached));
      }
    } catch (_) {}
  }

  Future<void> _saveCache(List<BlogPostItem> posts) async {
    try {
      await _storage.write(
        key: _cacheKey,
        value: jsonEncode(posts.take(30).map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> fetchBlogs() {
    final existing = _inFlightFetch;
    if (existing != null) return existing;
    final future = _fetchBlogsImpl();
    _inFlightFetch = future;
    future.whenComplete(() {
      if (identical(_inFlightFetch, future)) {
        _inFlightFetch = null;
      }
    });
    return future;
  }

  Future<void> _fetchBlogsImpl() async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _dio.get<Map<String, dynamic>>(_apiUrl);
      if (!mounted) return;
      final rawList = (res.data?['data'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>();
      final posts = rawList.map(BlogPostItem.fromJson).toList();
      posts.sort((a, b) {
        final da = a.publishedAt?.millisecondsSinceEpoch ?? 0;
        final db = b.publishedAt?.millisecondsSinceEpoch ?? 0;
        return db.compareTo(da);
      });
      state = state.copyWith(
        posts: posts,
        isLoading: false,
        clearError: true,
      );
      if (!_seededSync && posts.isNotEmpty) {
        _seededSync = true;
        final ids = posts
            .map((p) => p.id.isNotEmpty ? p.id : p.slug)
            .where((id) => id.isNotEmpty)
            .toList();
        await BackgroundSyncService.seedKnownItems(blogIds: ids);
      }
      await _saveCache(posts);
      unawaited(_prefetchCovers(posts));
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: state.posts.isEmpty ? 'Failed to load blogs: $e' : null,
      );
    }
  }

  Future<void> _prefetchCovers(List<BlogPostItem> posts) async {
    final urls = posts
        .map((p) => p.coverImage)
        .whereType<String>()
        .where((u) => u.startsWith('http'));
    await ImageCacheService.prefetchUrls(urls);
  }

  void setQuery(String q) {
    state = state.copyWith(query: q);
  }

  void setSelectedTag(String tag) {
    state = state.copyWith(selectedTag: tag);
  }

  @override
  void dispose() {
    _dio.close();
    super.dispose();
  }
}

final blogsProvider = StateNotifierProvider<BlogsNotifier, BlogsState>((ref) {
  return BlogsNotifier();
});

