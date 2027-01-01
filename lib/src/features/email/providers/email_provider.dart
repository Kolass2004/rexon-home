import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/services/gmail_api_client.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';

@immutable
class EmailState {
  final EmailFolder folder;
  final String searchQuery;
  final List<EmailMessage> messages;
  final String? nextPageToken;
  final bool isLoading;
  final bool isLoadingMore;
  final bool isSending;
  final bool isShowingCached;
  final String? error;

  const EmailState({
    this.folder = EmailFolder.inbox,
    this.searchQuery = '',
    this.messages = const [],
    this.nextPageToken,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isSending = false,
    this.isShowingCached = false,
    this.error,
  });

  int get unreadCount => messages.where((m) => m.isUnread).length;

  EmailState copyWith({
    EmailFolder? folder,
    String? searchQuery,
    List<EmailMessage>? messages,
    String? nextPageToken,
    bool clearNextPageToken = false,
    bool? isLoading,
    bool? isLoadingMore,
    bool? isSending,
    bool? isShowingCached,
    String? error,
    bool clearError = false,
  }) {
    return EmailState(
      folder: folder ?? this.folder,
      searchQuery: searchQuery ?? this.searchQuery,
      messages: messages ?? this.messages,
      nextPageToken:
          clearNextPageToken ? null : (nextPageToken ?? this.nextPageToken),
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isSending: isSending ?? this.isSending,
      isShowingCached: isShowingCached ?? this.isShowingCached,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class EmailNotifier extends StateNotifier<EmailState> {
  static const _storage = FlutterSecureStorage();
  static const _cacheKey = 'rexon_home_email_folders_v1';
  static const _threadCacheKey = 'rexon_home_email_threads_v1';
  static const _folderStaleDuration = Duration(seconds: 45);
  static const _threadStaleDuration = Duration(minutes: 2);
  static const _maxCachedFolderMessages = 50;
  static const _maxCachedThreads = 60;

  final Ref _ref;
  final GmailApiClient _client;
  final Map<EmailFolder, List<EmailMessage>> _folderCache = {};
  final Map<EmailFolder, DateTime> _folderFetchedAt = {};
  final Map<String, EmailThread> _threadCache = {};
  final Map<String, DateTime> _threadFetchedAt = {};
  final Map<String, GmailListResult> _searchCache = {};
  final Completer<void> _cacheReadyCompleter = Completer<void>();
  Directory? _overrideCacheDir;
  Timer? _searchDebounce;
  bool _prefetching = false;
  int _refreshGen = 0;

  EmailNotifier(
    this._ref, {
    GmailApiClient? client,
    Directory? cacheDir,
  })  : _client = client ?? GmailApiClient(),
        _overrideCacheDir = cacheDir,
        super(const EmailState()) {
    unawaited(_bootstrap());
  }

  EmailThread? getCachedThread(String threadId) => _threadCache[threadId];

  bool isThreadStale(String threadId) {
    final ts = _threadFetchedAt[threadId];
    if (ts == null) return true;
    return DateTime.now().difference(ts) > _threadStaleDuration;
  }

  Future<EmailThread?> loadCachedThread(String threadId) async {
    await _cacheReadyCompleter.future;
    final mem = _threadCache[threadId];
    if (mem != null && mem.messages.isNotEmpty) return mem;
    return _readThreadFile(threadId);
  }

  @visibleForTesting
  Future<void> persistThreadForTest(EmailThread thread) =>
      _saveThreadToCache(thread);

  @visibleForTesting
  Future<void> persistFolderForTest(
    EmailFolder folder,
    List<EmailMessage> msgs,
  ) =>
      _saveFolderCache(folder, msgs, fetchedAt: DateTime.now());

  Future<Directory?> _resolveCacheDir() async {
    if (_overrideCacheDir != null) {
      if (!await _overrideCacheDir!.exists()) {
        await _overrideCacheDir!.create(recursive: true);
      }
      return _overrideCacheDir;
    }
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/email_cache_v2');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _overrideCacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  String _safeThreadFilename(String threadId) {
    final clean = threadId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return clean.isEmpty ? 'thread' : clean;
  }

  Future<EmailThread?> _readThreadFile(String threadId) async {
    try {
      final dir = await _resolveCacheDir();
      if (dir == null) return null;
      final path = '${dir.path}/threads/${_safeThreadFilename(threadId)}.json';
      final decoded = await Isolate.run<Map<String, dynamic>?>(() {
        final file = File(path);
        if (!file.existsSync()) return null;
        final raw = file.readAsStringSync();
        if (raw.isEmpty) return null;
        final parsed = jsonDecode(raw);
        return parsed is Map<String, dynamic> ? parsed : null;
      });
      if (decoded == null) return null;
      final thread = EmailThread.fromCacheJson(decoded);
      if (thread.id.isEmpty || thread.messages.isEmpty) return null;
      final tsRaw = decoded['cachedAt'] as String?;
      final cachedAt = tsRaw != null ? DateTime.tryParse(tsRaw) : null;
      _threadCache[threadId] = thread;
      if (cachedAt != null) {
        _threadFetchedAt[threadId] = cachedAt;
      }
      return thread;
    } catch (_) {
      return null;
    }
  }

  Future<void> _bootstrap() async {
    await _loadCache();
    final auth = _ref.read(googleAuthProvider);
    if (auth.isSignedIn && auth.hasScopes) {
      unawaited(refresh());
    }
  }

  Future<void> _loadCache() async {
    try {
      // 1. Prefer fast file-backed folder cache decoded off the UI isolate.
      bool loadedFromDisk = false;
      final dir = await _resolveCacheDir();
      if (dir != null) {
        final foldersPath = '${dir.path}/folders.json';
        final decoded = await Isolate.run<Map<String, dynamic>?>(() {
          final foldersFile = File(foldersPath);
          if (!foldersFile.existsSync()) return null;
          final raw = foldersFile.readAsStringSync();
          if (raw.isEmpty) return null;
          final parsed = jsonDecode(raw);
          return parsed is Map<String, dynamic> ? parsed : null;
        });
        if (decoded != null) {
          final foldersMap =
              decoded['folders'] as Map<String, dynamic>? ?? decoded;
          for (final folder in EmailFolder.values) {
            final list = foldersMap[folder.name];
            if (list is List) {
              _folderCache[folder] = list
                  .whereType<Map<String, dynamic>>()
                  .map(EmailMessage.fromCacheJson)
                  .toList();
            }
          }
          final tsMap = decoded['fetchedAt'] as Map<String, dynamic>?;
          if (tsMap != null) {
            for (final folder in EmailFolder.values) {
              final ts = tsMap[folder.name] as String?;
              final parsed = ts != null ? DateTime.tryParse(ts) : null;
              if (parsed != null) _folderFetchedAt[folder] = parsed;
            }
          }
          loadedFromDisk = _folderCache.isNotEmpty;
        }
      }

      // 2. Migrate legacy FlutterSecureStorage caches only if disk cache does not exist yet.
      if (!loadedFromDisk) {
        final raw = await _storage.read(key: _cacheKey);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            for (final folder in EmailFolder.values) {
              final list = decoded[folder.name];
              if (list is List) {
                _folderCache[folder] = list
                    .whereType<Map<String, dynamic>>()
                    .map(EmailMessage.fromCacheJson)
                    .toList();
              }
            }
          }
        }
        final rawThreads = await _storage.read(key: _threadCacheKey);
        if (rawThreads != null && rawThreads.isNotEmpty) {
          final decoded = jsonDecode(rawThreads);
          if (decoded is Map<String, dynamic>) {
            for (final entry in decoded.entries) {
              if (entry.value is Map<String, dynamic>) {
                final thread = EmailThread.fromCacheJson(
                  entry.value as Map<String, dynamic>,
                );
                if (thread.id.isNotEmpty && thread.messages.isNotEmpty) {
                  _threadCache[entry.key] = thread;
                }
              }
            }
          }
        }
      }

      final activeCached = _folderCache[state.folder];
      if (mounted &&
          activeCached != null &&
          activeCached.isNotEmpty &&
          state.messages.isEmpty) {
        state = state.copyWith(
          messages: activeCached,
          isShowingCached: true,
        );
      }

      if (!loadedFromDisk && _folderCache.isNotEmpty) {
        unawaited(_writeFoldersDiskCache());
      }
      if (loadedFromDisk || _folderCache.isNotEmpty) {
        // Retire legacy EncryptedSharedPreferences caches once migrated to file storage.
        unawaited(_storage.delete(key: _cacheKey).catchError((_) {}));
        unawaited(_storage.delete(key: _threadCacheKey).catchError((_) {}));
      }
    } catch (_) {}

    if (!_cacheReadyCompleter.isCompleted) {
      _cacheReadyCompleter.complete();
    }
  }

  Future<void> _writeFoldersDiskCache() async {
    try {
      final dir = await _resolveCacheDir();
      if (dir == null) return;
      final payload = <String, dynamic>{
        'folders': <String, dynamic>{
          for (final entry in _folderCache.entries)
            entry.key.name: entry.value
                .take(_maxCachedFolderMessages)
                .map((m) => m.toCacheJson())
                .toList(),
        },
        'fetchedAt': <String, String>{
          for (final entry in _folderFetchedAt.entries)
            entry.key.name: entry.value.toIso8601String(),
        },
      };
      final path = '${dir.path}/folders.json';
      await Isolate.run(() {
        File(path).writeAsStringSync(jsonEncode(payload), flush: false);
      });
    } catch (_) {}
  }

  Future<void> _saveFolderCache(
    EmailFolder folder,
    List<EmailMessage> msgs, {
    DateTime? fetchedAt,
  }) async {
    if (state.searchQuery.isNotEmpty) return;
    _folderCache[folder] = msgs;
    if (fetchedAt != null) {
      _folderFetchedAt[folder] = fetchedAt;
    }
    await _writeFoldersDiskCache();
  }

  Future<void> _saveThreadToCache(EmailThread thread) async {
    if (thread.id.isEmpty || thread.messages.isEmpty) return;
    final now = DateTime.now();
    _threadCache.remove(thread.id);
    _threadCache[thread.id] = thread;
    _threadFetchedAt[thread.id] = now;
    while (_threadCache.length > _maxCachedThreads) {
      final oldestId = _threadCache.keys.first;
      _threadCache.remove(oldestId);
      _threadFetchedAt.remove(oldestId);
      unawaited(_deleteThreadFile(oldestId));
    }
    try {
      final dir = await _resolveCacheDir();
      if (dir == null) return;
      final threadsDirPath = '${dir.path}/threads';
      final filePath = '$threadsDirPath/${_safeThreadFilename(thread.id)}.json';
      final json = thread.toCacheJson()
        ..['cachedAt'] = now.toIso8601String();
      await Isolate.run(() {
        final threadsDir = Directory(threadsDirPath);
        if (!threadsDir.existsSync()) {
          threadsDir.createSync(recursive: true);
        }
        final encoded = jsonEncode(json);
        // Guard against pathological multi-MB newsletters blocking disk cache.
        if (encoded.length <= 1536 * 1024) {
          File(filePath).writeAsStringSync(encoded, flush: false);
        }
      });
    } catch (_) {}
  }

  Future<void> _deleteThreadFile(String threadId) async {
    try {
      final dir = await _resolveCacheDir();
      if (dir == null) return;
      final file = File(
        '${dir.path}/threads/${_safeThreadFilename(threadId)}.json',
      );
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  void _syncCachesForMessageMutation(
    Set<String> messageIds,
    EmailMessage? Function(EmailMessage current) transform,
  ) {
    // Update every cached folder list consistently.
    for (final folder in _folderCache.keys.toList()) {
      final existing = _folderCache[folder];
      if (existing == null) continue;
      final next = <EmailMessage>[];
      for (final msg in existing) {
        if (!messageIds.contains(msg.id)) {
          next.add(msg);
          continue;
        }
        final updated = transform(msg);
        if (updated == null) continue;
        // Drop from folder-specific views when labels no longer match.
        if (folder == EmailFolder.unread && !updated.isUnread) continue;
        if (folder == EmailFolder.starred && !updated.isStarred) continue;
        if (folder == EmailFolder.inbox && !updated.isInInbox) continue;
        if (folder == EmailFolder.trash && !updated.isTrash) continue;
        next.add(updated);
      }
      _folderCache[folder] = next;
    }
    unawaited(_writeFoldersDiskCache());

    // Update cached threads containing these messages.
    for (final tid in _threadCache.keys.toList()) {
      final thread = _threadCache[tid]!;
      var changed = false;
      final updatedMsgs = <EmailMessage>[];
      for (final m in thread.messages) {
        if (messageIds.contains(m.id)) {
          final next = transform(m);
          changed = true;
          if (next != null) updatedMsgs.add(next);
        } else {
          updatedMsgs.add(m);
        }
      }
      if (changed && updatedMsgs.isNotEmpty) {
        unawaited(
          _saveThreadToCache(EmailThread(id: thread.id, messages: updatedMsgs)),
        );
      }
    }
  }

  Future<void> _prefetchTopThreads(List<EmailMessage> msgs) async {
    if (_prefetching || msgs.isEmpty) return;
    _prefetching = true;
    try {
      final headers = await _readHeaders();
      if (headers == null) return;
      for (final msg in msgs.take(5)) {
        final tid = msg.threadId.isNotEmpty ? msg.threadId : msg.id;
        if (tid.isEmpty || _threadCache.containsKey(tid)) continue;
        final fromDisk = await _readThreadFile(tid);
        if (fromDisk != null) continue;
        try {
          final thread = await _client.getThread(headers, tid);
          await _saveThreadToCache(thread);
        } catch (_) {}
      }
    } finally {
      _prefetching = false;
    }
  }

  Future<Map<String, String>?> _readHeaders() {
    return _ref.read(googleAuthProvider.notifier).getGmailAuthHeaders();
  }

  Future<Map<String, String>?> _modifyHeaders() async {
    final notifier = _ref.read(googleAuthProvider.notifier);
    final headers = await notifier.getGmailAuthHeaders(
      requireModify: true,
      promptIfUnauthorized: true,
    );
    return headers;
  }

  Future<void> refresh({bool force = true}) async {
    await _cacheReadyCompleter.future;
    if (!mounted) return;
    final auth = _ref.read(googleAuthProvider);
    if (!auth.isSignedIn || !auth.hasScopes) {
      state = state.copyWith(isLoading: false);
      return;
    }

    final gen = ++_refreshGen;
    final requestedFolder = state.folder;
    final queryKey = '${requestedFolder.name}::${state.searchQuery.trim()}';

    // Serve warm search cache immediately while refreshing only when forced.
    if (state.searchQuery.isNotEmpty && !force) {
      final cachedSearch = _searchCache[queryKey];
      if (cachedSearch != null) {
        state = state.copyWith(
          messages: cachedSearch.messages,
          nextPageToken: cachedSearch.nextPageToken,
          clearNextPageToken: cachedSearch.nextPageToken == null,
          isLoading: false,
          isShowingCached: true,
          clearError: true,
        );
        return;
      }
    }

    if (!force && state.searchQuery.isEmpty) {
      final cached = _folderCache[requestedFolder];
      final fetchedAt = _folderFetchedAt[requestedFolder];
      if (cached != null &&
          cached.isNotEmpty &&
          fetchedAt != null &&
          DateTime.now().difference(fetchedAt) < _folderStaleDuration) {
        state = state.copyWith(
          messages: cached,
          isLoading: false,
          isShowingCached: true,
          clearError: true,
        );
        return;
      }
    }

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final headers = await _readHeaders();
      if (!mounted || gen != _refreshGen) return;
      if (headers == null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      final res = await _client.listMessages(
        headers,
        folder: requestedFolder,
        searchQuery: state.searchQuery,
      );
      if (!mounted || gen != _refreshGen) return;
      if (state.folder == requestedFolder) {
        state = state.copyWith(
          messages: res.messages,
          nextPageToken: res.nextPageToken,
          clearNextPageToken: res.nextPageToken == null,
          isLoading: false,
          isShowingCached: false,
          clearError: true,
        );
      } else {
        state = state.copyWith(isLoading: false);
      }
      if (state.searchQuery.trim().isNotEmpty) {
        _searchCache.remove(queryKey);
        _searchCache[queryKey] = res;
        while (_searchCache.length > 12) {
          _searchCache.remove(_searchCache.keys.first);
        }
      } else {
        unawaited(
          _saveFolderCache(
            requestedFolder,
            res.messages,
            fetchedAt: DateTime.now(),
          ),
        );
      }
      if (requestedFolder == EmailFolder.inbox && state.searchQuery.isEmpty) {
        unawaited(_prefetchTopThreads(res.messages));
      }
    } catch (e) {
      if (!mounted || gen != _refreshGen) return;
      state = state.copyWith(
        isLoading: false,
        isShowingCached: state.messages.isNotEmpty,
        error: e.toString(),
      );
    }
  }

  Future<void> loadMore() async {
    final token = state.nextPageToken;
    if (token == null || token.isEmpty || state.isLoadingMore) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      final headers = await _readHeaders();
      if (headers == null) {
        state = state.copyWith(isLoadingMore: false);
        return;
      }
      final res = await _client.listMessages(
        headers,
        folder: state.folder,
        searchQuery: state.searchQuery,
        pageToken: token,
      );
      state = state.copyWith(
        messages: [...state.messages, ...res.messages],
        nextPageToken: res.nextPageToken,
        clearNextPageToken: res.nextPageToken == null,
        isLoadingMore: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }

  Future<void> setFolder(EmailFolder folder) async {
    if (state.folder == folder && state.searchQuery.isEmpty) return;
    await _cacheReadyCompleter.future;
    final cached =
        state.searchQuery.isEmpty ? (_folderCache[folder] ?? const []) : const <EmailMessage>[];
    state = state.copyWith(
      folder: folder,
      messages: cached,
      isShowingCached: cached.isNotEmpty,
      clearNextPageToken: true,
      clearError: true,
    );
    await refresh(force: false);
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query, clearNextPageToken: true);
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      final cached = _folderCache[state.folder];
      if (cached != null) {
        state = state.copyWith(
          messages: cached,
          isShowingCached: true,
          clearError: true,
        );
      }
      unawaited(refresh(force: false));
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(refresh(force: true));
    });
  }

  Future<EmailThread> fetchThread(
    String threadId, {
    String? messageId,
    bool forceRefresh = false,
  }) async {
    await _cacheReadyCompleter.future;
    final memOrDisk = _threadCache[threadId] ?? await _readThreadFile(threadId);
    if (!forceRefresh && memOrDisk != null) {
      final auth = _ref.read(googleAuthProvider);
      if (auth.hasGmailModifyScope && memOrDisk.isUnread) {
        final unreadIds = memOrDisk.messages
            .where((m) => m.isUnread)
            .map((m) => m.id)
            .toList();
        if (unreadIds.isNotEmpty) {
          unawaited(_markIdsReadSilently(unreadIds));
        }
      }
      return memOrDisk;
    }

    final headers = await _readHeaders();
    if (headers == null) {
      if (memOrDisk != null) return memOrDisk;
      throw const GmailApiException('Google Mail authorization required.');
    }
    final thread = await _client.getThread(headers, threadId);
    unawaited(_saveThreadToCache(thread));

    // If user already granted gmail.modify, quietly mark unread messages as read.
    final auth = _ref.read(googleAuthProvider);
    if (auth.hasGmailModifyScope && thread.isUnread) {
      final unreadIds = thread.messages
          .where((m) => m.isUnread)
          .map((m) => m.id)
          .toList();
      if (unreadIds.isNotEmpty) {
        unawaited(_markIdsReadSilently(unreadIds));
      }
    }
    return thread;
  }

  Future<void> _markIdsReadSilently(List<String> ids) async {
    try {
      final modHeaders = await _ref
          .read(googleAuthProvider.notifier)
          .getGmailAuthHeaders(requireModify: true, promptIfUnauthorized: false);
      if (modHeaders == null) return;
      for (final id in ids) {
        await _client.modifyLabels(
          modHeaders,
          messageId: id,
          removeLabels: const ['UNREAD'],
        );
      }
      final idSet = ids.toSet();
      state = state.copyWith(
        messages: [
          for (final m in state.messages)
            if (idSet.contains(m.id))
              m.copyWith(
                labelIds: m.labelIds.where((l) => l != 'UNREAD').toList(),
              )
            else
              m,
        ],
      );
      _syncCachesForMessageMutation(
        idSet,
        (m) => m.copyWith(
          labelIds: m.labelIds.where((l) => l != 'UNREAD').toList(),
        ),
      );
      unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    } catch (_) {}
  }

  Future<bool> toggleRead(EmailMessage msg) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final markRead = msg.isUnread;
    await _client.modifyLabels(
      headers,
      messageId: msg.id,
      addLabels: markRead ? const [] : const ['UNREAD'],
      removeLabels: markRead ? const ['UNREAD'] : const [],
    );
    final nextLabels = markRead
        ? msg.labelIds.where((l) => l != 'UNREAD').toList()
        : {...msg.labelIds, 'UNREAD'}.toList();
    state = state.copyWith(
      messages: [
        for (final m in state.messages)
          if (m.id == msg.id) m.copyWith(labelIds: nextLabels) else m,
      ],
    );
    _syncCachesForMessageMutation(
      {msg.id},
      (m) => m.copyWith(labelIds: nextLabels),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> toggleStar(EmailMessage msg) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final star = !msg.isStarred;
    await _client.modifyLabels(
      headers,
      messageId: msg.id,
      addLabels: star ? const ['STARRED'] : const [],
      removeLabels: star ? const [] : const ['STARRED'],
    );
    final nextLabels = star
        ? {...msg.labelIds, 'STARRED'}.toList()
        : msg.labelIds.where((l) => l != 'STARRED').toList();

    final nextList = (state.folder == EmailFolder.starred && !star)
        ? state.messages.where((m) => m.id != msg.id).toList()
        : [
            for (final m in state.messages)
              if (m.id == msg.id) m.copyWith(labelIds: nextLabels) else m,
          ];
    state = state.copyWith(messages: nextList);
    _syncCachesForMessageMutation(
      {msg.id},
      (m) => m.copyWith(labelIds: nextLabels),
    );
    return true;
  }

  Future<bool> archiveMessage(EmailMessage msg) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    await _client.modifyLabels(
      headers,
      messageId: msg.id,
      removeLabels: const ['INBOX'],
    );
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != msg.id).toList(),
    );
    _syncCachesForMessageMutation(
      {msg.id},
      (m) => m.copyWith(
        labelIds: m.labelIds.where((l) => l != 'INBOX').toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> moveToTrash(EmailMessage msg) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    await _client.trashMessage(headers, msg.id);
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != msg.id).toList(),
    );
    _syncCachesForMessageMutation(
      {msg.id},
      (m) => m.copyWith(
        labelIds: {
          ...m.labelIds.where((l) => l != 'INBOX'),
          'TRASH',
        }.toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> restoreFromTrash(EmailMessage msg) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    await _client.untrashMessage(headers, msg.id);
    state = state.copyWith(
      messages: state.messages.where((m) => m.id != msg.id).toList(),
    );
    _syncCachesForMessageMutation(
      {msg.id},
      (m) => m.copyWith(
        labelIds: {
          ...m.labelIds.where((l) => l != 'TRASH'),
          'INBOX',
        }.toList(),
      ),
    );
    return true;
  }

  Future<bool> batchMarkRead(
    List<EmailMessage> msgs, {
    required bool markRead,
  }) async {
    if (msgs.isEmpty) return false;
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final ids = msgs.map((m) => m.id).toList();
    await _client.batchModifyLabels(
      headers,
      messageIds: ids,
      addLabels: markRead ? const [] : const ['UNREAD'],
      removeLabels: markRead ? const ['UNREAD'] : const [],
    );
    final idSet = ids.toSet();
    final updated = [
      for (final m in state.messages)
        if (idSet.contains(m.id))
          m.copyWith(
            labelIds: markRead
                ? m.labelIds.where((l) => l != 'UNREAD').toList()
                : {...m.labelIds, 'UNREAD'}.toList(),
          )
        else
          m,
    ];
    state = state.copyWith(messages: updated);
    _syncCachesForMessageMutation(
      idSet,
      (m) => m.copyWith(
        labelIds: markRead
            ? m.labelIds.where((l) => l != 'UNREAD').toList()
            : {...m.labelIds, 'UNREAD'}.toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> batchSetStarred(
    List<EmailMessage> msgs, {
    required bool starred,
  }) async {
    if (msgs.isEmpty) return false;
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final ids = msgs.map((m) => m.id).toList();
    await _client.batchModifyLabels(
      headers,
      messageIds: ids,
      addLabels: starred ? const ['STARRED'] : const [],
      removeLabels: starred ? const [] : const ['STARRED'],
    );
    final idSet = ids.toSet();
    final updated = (state.folder == EmailFolder.starred && !starred)
        ? state.messages.where((m) => !idSet.contains(m.id)).toList()
        : [
            for (final m in state.messages)
              if (idSet.contains(m.id))
                m.copyWith(
                  labelIds: starred
                      ? {...m.labelIds, 'STARRED'}.toList()
                      : m.labelIds.where((l) => l != 'STARRED').toList(),
                )
              else
                m,
          ];
    state = state.copyWith(messages: updated);
    _syncCachesForMessageMutation(
      idSet,
      (m) => m.copyWith(
        labelIds: starred
            ? {...m.labelIds, 'STARRED'}.toList()
            : m.labelIds.where((l) => l != 'STARRED').toList(),
      ),
    );
    return true;
  }

  Future<bool> batchArchive(List<EmailMessage> msgs) async {
    if (msgs.isEmpty) return false;
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final ids = msgs.map((m) => m.id).toList();
    await _client.batchModifyLabels(
      headers,
      messageIds: ids,
      removeLabels: const ['INBOX'],
    );
    final idSet = ids.toSet();
    final remaining = state.messages.where((m) => !idSet.contains(m.id)).toList();
    state = state.copyWith(messages: remaining);
    _syncCachesForMessageMutation(
      idSet,
      (m) => m.copyWith(
        labelIds: m.labelIds.where((l) => l != 'INBOX').toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> batchMoveToTrash(List<EmailMessage> msgs) async {
    if (msgs.isEmpty) return false;
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final ids = msgs.map((m) => m.id).toList();
    await _client.batchModifyLabels(
      headers,
      messageIds: ids,
      addLabels: const ['TRASH'],
      removeLabels: const ['INBOX'],
    );
    final idSet = ids.toSet();
    final remaining = state.messages.where((m) => !idSet.contains(m.id)).toList();
    state = state.copyWith(messages: remaining);
    _syncCachesForMessageMutation(
      idSet,
      (m) => m.copyWith(
        labelIds: {
          ...m.labelIds.where((l) => l != 'INBOX'),
          'TRASH',
        }.toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> batchRestoreFromTrash(List<EmailMessage> msgs) async {
    if (msgs.isEmpty) return false;
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final ids = msgs.map((m) => m.id).toList();
    await _client.batchModifyLabels(
      headers,
      messageIds: ids,
      addLabels: const ['INBOX'],
      removeLabels: const ['TRASH'],
    );
    final idSet = ids.toSet();
    final remaining = state.messages.where((m) => !idSet.contains(m.id)).toList();
    state = state.copyWith(messages: remaining);
    _syncCachesForMessageMutation(
      idSet,
      (m) => m.copyWith(
        labelIds: {
          ...m.labelIds.where((l) => l != 'TRASH'),
          'INBOX',
        }.toList(),
      ),
    );
    unawaited(_ref.read(homeProvider.notifier).fetchGoogleData());
    return true;
  }

  Future<bool> sendEmail({
    required String to,
    String cc = '',
    String bcc = '',
    required String subject,
    required String body,
    String? threadId,
    String? inReplyTo,
    List<File> attachments = const [],
    List<String>? attachmentNames,
  }) async {
    state = state.copyWith(isSending: true, clearError: true);
    try {
      final headers = await _modifyHeaders();
      if (headers == null) {
        state = state.copyWith(
          isSending: false,
          error: 'Gmail send permission is required.',
        );
        return false;
      }
      final fromEmail = _ref.read(googleAuthProvider).effectiveEmail;
      await _client.sendMessage(
        headers,
        fromEmail: fromEmail,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        body: body,
        threadId: threadId,
        inReplyTo: inReplyTo,
        attachments: attachments,
        attachmentNames: attachmentNames,
      );
      state = state.copyWith(isSending: false);
      unawaited(refresh());
      return true;
    } catch (e) {
      state = state.copyWith(isSending: false, error: e.toString());
      return false;
    }
  }

  Future<bool> saveDraft({
    String to = '',
    String cc = '',
    String bcc = '',
    String subject = '',
    String body = '',
    String? threadId,
    String? inReplyTo,
    List<File> attachments = const [],
    List<String>? attachmentNames,
  }) async {
    final headers = await _modifyHeaders();
    if (headers == null) return false;
    final fromEmail = _ref.read(googleAuthProvider).effectiveEmail;
    await _client.saveDraft(
      headers,
      fromEmail: fromEmail,
      to: to,
      cc: cc,
      bcc: bcc,
      subject: subject,
      body: body,
      threadId: threadId,
      inReplyTo: inReplyTo,
      attachments: attachments,
      attachmentNames: attachmentNames,
    );
    return true;
  }

  Future<String> downloadAttachment(
    String messageId,
    EmailAttachment attachment,
  ) async {
    final headers = await _readHeaders();
    if (headers == null) {
      throw const GmailApiException('Google Mail authorization required.');
    }

    Directory dir;
    final localPath = _ref.read(localStorageProvider).currentPath;
    if (localPath.isNotEmpty && await Directory(localPath).exists()) {
      dir = Directory(localPath);
    } else if (Platform.isAndroid &&
        await Directory('/storage/emulated/0/Download').exists()) {
      dir = Directory('/storage/emulated/0/Download');
    } else {
      dir = await getApplicationDocumentsDirectory();
    }

    final name = Formatters.sanitizePathSegment(
      attachment.filename,
      fallback: 'attachment',
    );
    var target = File('${dir.path}/$name');
    if (!Formatters.isPathWithin(dir.path, target.path)) {
      throw const GmailApiException('Unsafe attachment filename.');
    }
    if (await target.exists()) {
      final dot = name.lastIndexOf('.');
      final base = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      var i = 1;
      while (await target.exists()) {
        target = File('${dir.path}/${base}_$i$ext');
        i++;
      }
    }

    await _client.downloadAttachment(
      headers,
      messageId: messageId,
      attachmentId: attachment.attachmentId,
      destinationPath: target.path,
    );
    final current = _ref.read(localStorageProvider).currentPath;
    if (current.isNotEmpty) {
      unawaited(_ref.read(localStorageProvider.notifier).loadDirectory(current));
    }
    return target.path;
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _client.close();
    super.dispose();
  }
}

final emailProvider = StateNotifierProvider<EmailNotifier, EmailState>((ref) {
  return EmailNotifier(ref);
});

