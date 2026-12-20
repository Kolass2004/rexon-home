import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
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
  final String? error;

  const EmailState({
    this.folder = EmailFolder.inbox,
    this.searchQuery = '',
    this.messages = const [],
    this.nextPageToken,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.isSending = false,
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
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class EmailNotifier extends StateNotifier<EmailState> {
  static const _storage = FlutterSecureStorage();
  static const _cacheKey = 'rexon_home_email_folders_v1';
  static const _threadCacheKey = 'rexon_home_email_threads_v1';

  final Ref _ref;
  final GmailApiClient _client;
  final Map<EmailFolder, List<EmailMessage>> _folderCache = {};
  final Map<String, EmailThread> _threadCache = {};
  Timer? _searchDebounce;
  bool _prefetching = false;

  EmailNotifier(this._ref, {GmailApiClient? client})
      : _client = client ?? GmailApiClient(),
        super(const EmailState()) {
    unawaited(_bootstrap());
  }

  EmailThread? getCachedThread(String threadId) => _threadCache[threadId];

  Future<void> _bootstrap() async {
    await _loadCache();
    final auth = _ref.read(googleAuthProvider);
    if (auth.isSignedIn && auth.hasScopes) {
      unawaited(refresh());
    }
  }

  Future<void> _loadCache() async {
    try {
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
        final inboxCached = _folderCache[state.folder];
        if (inboxCached != null &&
            inboxCached.isNotEmpty &&
            state.messages.isEmpty) {
          state = state.copyWith(messages: inboxCached);
        }
      }
    } catch (_) {}

    try {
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
    } catch (_) {}
  }

  Future<void> _saveFolderCache(
    EmailFolder folder,
    List<EmailMessage> msgs,
  ) async {
    if (state.searchQuery.isNotEmpty) return;
    _folderCache[folder] = msgs;
    try {
      final payload = <String, dynamic>{
        for (final entry in _folderCache.entries)
          entry.key.name:
              entry.value.take(30).map((m) => m.toCacheJson()).toList(),
      };
      await _storage.write(key: _cacheKey, value: jsonEncode(payload));
    } catch (_) {}
  }

  Future<void> _saveThreadToCache(EmailThread thread) async {
    if (thread.id.isEmpty || thread.messages.isEmpty) return;
    _threadCache.remove(thread.id);
    _threadCache[thread.id] = thread;
    while (_threadCache.length > 20) {
      _threadCache.remove(_threadCache.keys.first);
    }
    try {
      // Persist compact thread payloads (up to 120KB HTML per thread so storage stays snappy).
      final persistable = <String, dynamic>{};
      for (final entry in _threadCache.entries) {
        final json = entry.value.toCacheJson();
        final encodedLen = jsonEncode(json).length;
        if (encodedLen <= 140 * 1024) {
          persistable[entry.key] = json;
        }
      }
      await _storage.write(
        key: _threadCacheKey,
        value: jsonEncode(persistable),
      );
    } catch (_) {}
  }

  Future<void> _prefetchTopThreads(List<EmailMessage> msgs) async {
    if (_prefetching || msgs.isEmpty) return;
    _prefetching = true;
    try {
      final headers = await _readHeaders();
      if (headers == null) return;
      for (final msg in msgs.take(4)) {
        final tid = msg.threadId.isNotEmpty ? msg.threadId : msg.id;
        if (tid.isEmpty || _threadCache.containsKey(tid)) continue;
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

  Future<void> refresh() async {
    final auth = _ref.read(googleAuthProvider);
    if (!auth.isSignedIn || !auth.hasScopes) {
      state = state.copyWith(isLoading: false);
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final headers = await _readHeaders();
      if (headers == null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      final requestedFolder = state.folder;
      final res = await _client.listMessages(
        headers,
        folder: requestedFolder,
        searchQuery: state.searchQuery,
      );
      if (state.folder == requestedFolder) {
        state = state.copyWith(
          messages: res.messages,
          nextPageToken: res.nextPageToken,
          clearNextPageToken: res.nextPageToken == null,
          isLoading: false,
          clearError: true,
        );
      } else {
        state = state.copyWith(isLoading: false);
      }
      unawaited(_saveFolderCache(requestedFolder, res.messages));
      if (requestedFolder == EmailFolder.inbox && state.searchQuery.isEmpty) {
        unawaited(_prefetchTopThreads(res.messages));
      }
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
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
    final cached =
        state.searchQuery.isEmpty ? (_folderCache[folder] ?? const []) : const <EmailMessage>[];
    state = state.copyWith(
      folder: folder,
      messages: cached,
      clearNextPageToken: true,
      clearError: true,
    );
    await refresh();
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query, clearNextPageToken: true);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(refresh());
    });
  }

  Future<EmailThread> fetchThread(
    String threadId, {
    String? messageId,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _threadCache.containsKey(threadId)) {
      final cached = _threadCache[threadId]!;
      final auth = _ref.read(googleAuthProvider);
      if (auth.hasGmailModifyScope && cached.isUnread) {
        final unreadIds = cached.messages
            .where((m) => m.isUnread)
            .map((m) => m.id)
            .toList();
        if (unreadIds.isNotEmpty) {
          unawaited(_markIdsReadSilently(unreadIds));
        }
      }
      return cached;
    }

    final headers = await _readHeaders();
    if (headers == null) {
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
      state = state.copyWith(
        messages: [
          for (final m in state.messages)
            if (ids.contains(m.id))
              m.copyWith(
                labelIds: m.labelIds.where((l) => l != 'UNREAD').toList(),
              )
            else
              m,
        ],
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
    unawaited(_saveFolderCache(state.folder, updated));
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
    unawaited(_saveFolderCache(state.folder, updated));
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
    unawaited(_saveFolderCache(state.folder, remaining));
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
    unawaited(_saveFolderCache(state.folder, remaining));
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
    unawaited(_saveFolderCache(state.folder, remaining));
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

    final clean =
        attachment.filename.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
    final name = clean.isEmpty ? 'attachment' : clean;
    var target = File('${dir.path}/$name');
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
    super.dispose();
  }
}

final emailProvider = StateNotifierProvider<EmailNotifier, EmailState>((ref) {
  return EmailNotifier(ref);
});

