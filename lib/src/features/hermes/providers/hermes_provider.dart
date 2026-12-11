import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/home_widget_bridge.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/hermes/services/hermes_notification_service.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

class HermesState {
  final List<HermesSession> sessions;
  final String activeSessionId;
  final List<String> availableModels;
  final String selectedModel;
  final bool isStreaming;
  final bool loadingModels;
  final bool syncingCloud;
  final String? error;

  const HermesState({
    this.sessions = const [],
    this.activeSessionId = '',
    this.availableModels = const ['hermes-agent'],
    this.selectedModel = 'hermes-agent',
    this.isStreaming = false,
    this.loadingModels = false,
    this.syncingCloud = false,
    this.error,
  });

  HermesSession? get activeSession {
    for (final s in sessions) {
      if (s.id == activeSessionId) return s;
    }
    return sessions.firstOrNull;
  }

  HermesState copyWith({
    List<HermesSession>? sessions,
    String? activeSessionId,
    List<String>? availableModels,
    String? selectedModel,
    bool? isStreaming,
    bool? loadingModels,
    bool? syncingCloud,
    String? error,
    bool clearError = false,
  }) {
    return HermesState(
      sessions: sessions ?? this.sessions,
      activeSessionId: activeSessionId ?? this.activeSessionId,
      availableModels: availableModels ?? this.availableModels,
      selectedModel: selectedModel ?? this.selectedModel,
      isStreaming: isStreaming ?? this.isStreaming,
      loadingModels: loadingModels ?? this.loadingModels,
      syncingCloud: syncingCloud ?? this.syncingCloud,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class HermesNotifier extends StateNotifier<HermesState> {
  static const _storage = FlutterSecureStorage();
  static const _sessionsKey = 'rexon_home_hermes_sessions_v1';

  final Ref _ref;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 8),
  ));
  CancelToken? _cancelToken;
  bool _chatViewportVisible = false;
  String? _chatViewportSessionId;
  bool _seededCronSync = false;

  HermesNotifier(this._ref) : super(const HermesState()) {
    _ref.listen<GoogleAuthState>(googleAuthProvider, (prev, next) {
      if (next.isFirebaseLinked && !(prev?.isFirebaseLinked ?? false)) {
        syncAllHistory();
      }
    });
    _ref.listen<AppSettings>(settingsProvider, (prev, next) {
      if (prev?.hermesBaseUrl != next.hermesBaseUrl ||
          prev?.hermesApiKey != next.hermesApiKey) {
        unawaited(BackgroundSyncService.configureHermes(
          baseUrl: next.normalizedHermesUrl,
          apiKey: next.hermesApiKey,
        ));
      }
    });
    _bootstrap();
  }

  String get _baseUrl => _ref.read(settingsProvider).normalizedHermesUrl;
  String get _apiKey => _ref.read(settingsProvider).hermesApiKey;

  void setChatViewportVisible(bool visible, {String? sessionId}) {
    _chatViewportVisible = visible;
    _chatViewportSessionId = visible ? sessionId : null;
  }

  bool _isViewingSession(String sessionId) =>
      _chatViewportVisible &&
      (_chatViewportSessionId == null || _chatViewportSessionId == sessionId);

  Future<void> _bootstrap() async {
    await _loadSessions();
    if (state.sessions.isEmpty) {
      await newSession(save: false);
    }
    unawaited(BackgroundSyncService.configureHermes(
      baseUrl: _baseUrl,
      apiKey: _apiKey,
    ));
    unawaited(refreshModels());
    unawaited(syncAllHistory());
  }

  Future<void> _loadSessions() async {
    try {
      final raw = await _storage.read(key: _sessionsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final list = decoded
          .whereType<Map<String, dynamic>>()
          .map(HermesSession.fromJson)
          .where((s) => s.id.isNotEmpty)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      if (list.isNotEmpty) {
        final preferred =
            list.where((s) => !s.isCron).firstOrNull ?? list.first;
        state = state.copyWith(
          sessions: list,
          activeSessionId: preferred.id,
          selectedModel: preferred.model,
        );
        unawaited(HomeWidgetBridge.updateHermes(list, model: preferred.model));
      }
    } catch (_) {}
  }

  Future<void> _persistSessions() async {
    try {
      final chats = state.sessions.where((s) => !s.isCron).take(25);
      final crons = state.sessions.where((s) => s.isCron).take(15);
      final compact = [...chats, ...crons]
          .map((s) => s.copyWith(
                messages: s.messages
                    .map((m) => m.copyWith(isStreaming: false))
                    .toList()
                    .reversed
                    .take(80)
                    .toList()
                    .reversed
                    .toList(),
              ))
          .toList();
      await _storage.write(
        key: _sessionsKey,
        value: jsonEncode(compact.map((s) => s.toJson()).toList()),
      );
      unawaited(HomeWidgetBridge.updateHermes(
        state.sessions,
        model: state.selectedModel,
      ));
    } catch (_) {}
  }

  Future<void> refreshModels() async {
    state = state.copyWith(loadingModels: true);
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/v1/models',
        options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
      );
      final data = res.data?['data'] as List<dynamic>?;
      final ids = (data ?? [])
          .whereType<Map<String, dynamic>>()
          .map((m) => (m['id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
      if (ids.isNotEmpty) {
        final nextModel =
            ids.contains(state.selectedModel) ? state.selectedModel : ids.first;
        state = state.copyWith(
          availableModels: ids,
          selectedModel: nextModel,
          loadingModels: false,
        );
        return;
      }
    } catch (_) {}
    state = state.copyWith(loadingModels: false);
  }

  Future<void> newSession({bool save = true}) async {
    stopGenerating();
    final now = DateTime.now();
    final session = HermesSession(
      id: 'hermes_${now.millisecondsSinceEpoch}',
      title: 'New Session',
      model: state.selectedModel,
      createdAt: now,
      updatedAt: now,
    );
    state = state.copyWith(
      sessions: [session, ...state.sessions],
      activeSessionId: session.id,
      clearError: true,
    );
    if (save) await _persistSessions();
  }

  void selectSession(String sessionId) {
    if (state.isStreaming) stopGenerating();
    final found = state.sessions.where((s) => s.id == sessionId).firstOrNull;
    if (found == null) return;
    state = state.copyWith(
      activeSessionId: found.id,
      selectedModel: found.model,
      clearError: true,
    );
  }

  Future<void> deleteSession(String sessionId) async {
    final target = state.sessions.where((s) => s.id == sessionId).firstOrNull;
    final remaining = state.sessions.where((s) => s.id != sessionId).toList();
    if (target == null || !target.isCron) {
      unawaited(FirebaseSyncService.saveHermesChatHistoryDocument(remaining));
    }
    if (remaining.isEmpty) {
      state = state.copyWith(sessions: const [], activeSessionId: '');
      await newSession();
      return;
    }
    final nextActive = state.activeSessionId == sessionId
        ? remaining.first.id
        : state.activeSessionId;
    state = state.copyWith(sessions: remaining, activeSessionId: nextActive);
    await _persistSessions();
  }

  Future<void> openOrFetchSession(String sessionId) async {
    if (sessionId.isEmpty) return;
    final existing = state.sessions.where((s) => s.id == sessionId).firstOrNull;
    if (existing != null) {
      selectSession(sessionId);
      if (existing.messages.isEmpty) {
        unawaited(_hydrateRemoteSessionMessages(existing));
      }
      return;
    }

    // Fetch session detail + messages directly from Hermes API (e.g., opened from cron notification)
    try {
      final metaRes = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/api/sessions/$sessionId',
        options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
      );
      final rawMeta = metaRes.data?['session'] as Map<String, dynamic>?;
      final msgs = await _fetchRemoteMessages(sessionId);
      final startedSec = (rawMeta?['started_at'] as num?)?.toDouble();
      final lastSec = (rawMeta?['last_active'] as num?)?.toDouble() ??
          (rawMeta?['ended_at'] as num?)?.toDouble();
      final createdAt = startedSec != null
          ? DateTime.fromMillisecondsSinceEpoch((startedSec * 1000).round())
          : DateTime.now();
      final updatedAt = lastSec != null
          ? DateTime.fromMillisecondsSinceEpoch((lastSec * 1000).round())
          : DateTime.now();

      final session = HermesSession(
        id: sessionId,
        title: (rawMeta?['title'] as String?) ?? 'Hermes Cron',
        model: (rawMeta?['model'] as String?) ?? state.selectedModel,
        source: (rawMeta?['source'] as String?) ?? 'cron',
        createdAt: createdAt,
        updatedAt: updatedAt,
        messages: msgs,
      );
      _replaceSession(session, makeActive: true);
      await _persistSessions();
      if (!session.isCron) {
        unawaited(
            FirebaseSyncService.saveHermesChatHistoryDocument(state.sessions));
      }
    } catch (_) {}
  }

  Future<void> syncAllHistory() async {
    if (state.syncingCloud) return;
    state = state.copyWith(syncingCloud: true);
    try {
      await _syncWithFirebase();
      await fetchCronSessions();
    } finally {
      state = state.copyWith(syncingCloud: false);
    }
  }

  Future<void> _syncWithFirebase() async {
    final remote = await FirebaseSyncService.fetchHermesSessions();
    if (remote.isEmpty) {
      final nonEmptyChats = state.sessions
          .where((s) => !s.isCron && s.messages.isNotEmpty)
          .toList();
      if (nonEmptyChats.isNotEmpty) {
        await FirebaseSyncService.saveHermesChatHistoryDocument(nonEmptyChats);
      }
      return;
    }

    final mergedMap = <String, HermesSession>{};
    for (final s in state.sessions) {
      mergedMap[s.id] = s;
    }

    var needUpload = false;
    for (final r in remote) {
      final local = mergedMap[r.id];
      if (local == null) {
        mergedMap[r.id] = r;
      } else if (r.messages.length > local.messages.length ||
          (r.messages.length == local.messages.length &&
              r.updatedAt.isAfter(local.updatedAt))) {
        mergedMap[r.id] = r;
      } else if (local.messages.length > r.messages.length ||
          local.updatedAt.isAfter(r.updatedAt)) {
        needUpload = true;
      }
    }

    for (final s in state.sessions) {
      if (!s.isCron &&
          s.messages.isNotEmpty &&
          !remote.any((r) => r.id == s.id)) {
        needUpload = true;
      }
    }

    final sorted = mergedMap.values
        .where((s) =>
            s.messages.isNotEmpty || s.id == state.activeSessionId)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    if (sorted.isNotEmpty) {
      final activeExists = sorted.any((s) => s.id == state.activeSessionId);
      state = state.copyWith(
        sessions: sorted,
        activeSessionId:
            activeExists ? state.activeSessionId : sorted.first.id,
      );
      await _persistSessions();
    }

    if (needUpload) {
      await FirebaseSyncService.saveHermesChatHistoryDocument(state.sessions);
    }
  }

  Future<void> fetchCronSessions() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/api/sessions',
        queryParameters: {'source': 'cron', 'limit': 15},
        options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
      );
      final list = res.data?['data'] as List<dynamic>?;
      if (list == null || list.isEmpty) return;

      final cronIds = <String>[];
      var changed = false;
      final merged = Map<String, HermesSession>.fromEntries(
        state.sessions.map((s) => MapEntry(s.id, s)),
      );

      for (final raw in list.whereType<Map<String, dynamic>>()) {
        final id = (raw['id'] as String?) ?? '';
        if (id.isEmpty) continue;
        cronIds.add(id);
        final endedAt = raw['ended_at'];
        if (endedAt == null) continue;

        final existing = merged[id];
        if (existing != null && existing.messages.isNotEmpty) continue;

        final msgs = await _fetchRemoteMessages(id);
        if (msgs.isEmpty) continue;

        final startedSec = (raw['started_at'] as num?)?.toDouble();
        final lastSec = (raw['last_active'] as num?)?.toDouble() ??
            (endedAt as num?)?.toDouble();
        final session = HermesSession(
          id: id,
          title: (raw['title'] as String?) ?? 'Cron Report',
          model: (raw['model'] as String?) ?? 'hermes-agent',
          source: 'cron',
          createdAt: startedSec != null
              ? DateTime.fromMillisecondsSinceEpoch((startedSec * 1000).round())
              : DateTime.now(),
          updatedAt: lastSec != null
              ? DateTime.fromMillisecondsSinceEpoch((lastSec * 1000).round())
              : DateTime.now(),
          messages: msgs,
        );
        merged[id] = session;
        changed = true;
      }

      if (!_seededCronSync && cronIds.isNotEmpty) {
        _seededCronSync = true;
        unawaited(BackgroundSyncService.seedKnownItems(hermesCronIds: cronIds));
      }

      if (changed) {
        final sorted = merged.values.toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        state = state.copyWith(sessions: sorted);
        await _persistSessions();
      }
    } catch (_) {}
  }

  Future<void> _hydrateRemoteSessionMessages(HermesSession session) async {
    final msgs = await _fetchRemoteMessages(session.id);
    if (msgs.isEmpty) return;
    final updated = session.copyWith(messages: msgs);
    _replaceSession(updated, makeActive: false);
    await _persistSessions();
    if (!updated.isCron) {
      unawaited(
          FirebaseSyncService.saveHermesChatHistoryDocument(state.sessions));
    }
  }

  Future<List<HermesMessage>> _fetchRemoteMessages(String sessionId) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_baseUrl/api/sessions/$sessionId/messages',
        options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
      );
      final data = res.data?['data'] as List<dynamic>?;
      if (data == null) return const [];
      final out = <HermesMessage>[];
      for (final raw in data.whereType<Map<String, dynamic>>()) {
        final role = (raw['role'] as String?) ?? '';
        final content = (raw['content'] as String?)?.trim() ?? '';
        if ((role != 'user' && role != 'assistant') || content.isEmpty) {
          continue;
        }
        final ts = (raw['timestamp'] as num?)?.toDouble();
        final when = ts != null
            ? DateTime.fromMillisecondsSinceEpoch((ts * 1000).round())
            : DateTime.now();
        out.add(HermesMessage(
          id: 'srv_${raw['id'] ?? out.length}',
          role: role,
          text: content,
          timestamp: when,
        ));
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<void> setModel(String model) async {
    final active = state.activeSession;
    final updatedSessions = active == null
        ? state.sessions
        : state.sessions
            .map((s) => s.id == active.id ? s.copyWith(model: model) : s)
            .toList();
    state = state.copyWith(
      selectedModel: model,
      sessions: updatedSessions,
    );
    await _persistSessions();
  }

  void stopGenerating() {
    _cancelToken?.cancel('Stopped by user');
    _cancelToken = null;
    if (state.isStreaming) {
      final active = state.activeSession;
      if (active != null) {
        final msgs = active.messages
            .map((m) => m.isStreaming ? m.copyWith(isStreaming: false) : m)
            .toList();
        _replaceSession(active.copyWith(messages: msgs));
      }
      state = state.copyWith(isStreaming: false);
      _persistSessions();
    }
  }

  void _replaceSession(HermesSession updated, {bool makeActive = true}) {
    final others = state.sessions.where((s) => s.id != updated.id).toList();
    final nextList = [updated, ...others]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    state = state.copyWith(
      sessions: nextList,
      activeSessionId: makeActive ? updated.id : state.activeSessionId,
    );
  }

  Future<void> sendMessage({
    required String text,
    List<HermesAttachment> attachments = const [],
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return;
    if (state.isStreaming) return;

    var session = state.activeSession;
    if (session == null) {
      await newSession(save: false);
      session = state.activeSession!;
    }

    final now = DateTime.now();
    final userMsg = HermesMessage(
      id: 'u_${now.millisecondsSinceEpoch}',
      role: 'user',
      text: trimmed,
      timestamp: now,
      attachments: attachments,
    );

    final assistantId = 'a_${now.millisecondsSinceEpoch + 1}';
    final placeholder = HermesMessage(
      id: assistantId,
      role: 'assistant',
      text: '',
      timestamp: DateTime.now(),
      isStreaming: true,
    );

    String nextTitle = session.title;
    if (session.messages.isEmpty) {
      final basis = trimmed.isNotEmpty
          ? trimmed
          : (attachments.isNotEmpty ? attachments.first.name : 'New Session');
      nextTitle = basis.length > 42 ? '${basis.substring(0, 42)}…' : basis;
    }

    final historyMessages = [...session.messages, userMsg];
    var workingSession = session.copyWith(
      title: nextTitle,
      model: state.selectedModel,
      updatedAt: now,
      messages: [...historyMessages, placeholder],
    );

    _replaceSession(workingSession);
    state = state.copyWith(isStreaming: true, clearError: true);
    await _persistSessions();

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    var partialStreamText = '';
    unawaited(HermesNotificationService.startBackgroundRun(nextTitle));

    try {
      final apiMessages = await _buildApiMessages(historyMessages);
      final payload = <String, dynamic>{
        'model': state.selectedModel,
        'messages': apiMessages,
        'stream': true,
        'user': workingSession.id,
      };

      final res = await _dio.post<ResponseBody>(
        '$_baseUrl/v1/chat/completions',
        data: payload,
        cancelToken: cancelToken,
        options: Options(
          headers: {
            'Authorization': 'Bearer $_apiKey',
            'Content-Type': 'application/json',
            'Accept': 'text/event-stream',
            'X-Session-Id': workingSession.id,
            'X-Hermes-Session-Key': workingSession.id,
          },
          responseType: ResponseType.stream,
          validateStatus: (c) => c != null && c < 600,
        ),
      );

      final statusCode = res.statusCode ?? 0;
      final body = res.data;
      if (statusCode >= 400 || body == null) {
        final rawErr = body != null ? await utf8.decodeStream(body.stream) : '';
        throw Exception(
          rawErr.isNotEmpty
              ? 'HTTP $statusCode: $rawErr'
              : 'HTTP $statusCode from Hermes',
        );
      }

      final contentType =
          res.headers.value('content-type')?.toLowerCase() ?? '';
      if (contentType.contains('application/json')) {
        final fullText = await utf8.decodeStream(body.stream);
        final decoded = jsonDecode(fullText) as Map<String, dynamic>;
        final reply = _extractNonStreamContent(decoded);
        _updateAssistantMessage(
          workingSession.id,
          assistantId,
          text: reply,
          isStreaming: false,
        );
        if (!_isViewingSession(workingSession.id) && reply.trim().isNotEmpty) {
          unawaited(HermesNotificationService.notifyReply(
            sessionId: workingSession.id,
            title: nextTitle,
            body: reply,
          ));
        }
      } else {
        var bufferText = '';
        var leftover = '';
        await for (final chunk
            in utf8.decoder.bind(body.stream.cast<List<int>>())) {
          if (cancelToken.isCancelled) break;
          leftover += chunk;
          final lines = leftover.split('\n');
          leftover = lines.removeLast();

          var updated = false;
          for (final rawLine in lines) {
            final line = rawLine.trim();
            if (!line.startsWith('data:')) continue;
            final dataStr = line.substring(5).trim();
            if (dataStr == '[DONE]' || dataStr.isEmpty) continue;
            try {
              final jsonObj = jsonDecode(dataStr) as Map<String, dynamic>;
              final delta = _extractStreamDelta(jsonObj);
              if (delta.isNotEmpty) {
                bufferText += delta;
                partialStreamText = bufferText;
                updated = true;
              }
            } catch (_) {}
          }

          if (updated) {
            _updateAssistantMessage(
              workingSession.id,
              assistantId,
              text: bufferText,
              isStreaming: true,
            );
          }
        }

        // Flush any remaining single JSON line or trailing data
        if (leftover.trim().isNotEmpty && bufferText.isEmpty) {
          final trimmedLeft = leftover.trim();
          if (trimmedLeft.startsWith('{')) {
            try {
              final decoded =
                  jsonDecode(trimmedLeft) as Map<String, dynamic>;
              bufferText = _extractNonStreamContent(decoded);
            } catch (_) {}
          }
        }

        final finalText = bufferText.isEmpty && !cancelToken.isCancelled
            ? '(Empty response)'
            : bufferText;
        _updateAssistantMessage(
          workingSession.id,
          assistantId,
          text: finalText,
          isStreaming: false,
        );
        if (!cancelToken.isCancelled &&
            !_isViewingSession(workingSession.id) &&
            finalText.trim().isNotEmpty) {
          unawaited(HermesNotificationService.notifyReply(
            sessionId: workingSession.id,
            title: nextTitle,
            body: finalText,
          ));
        }
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) {
        _updateAssistantMessage(
          workingSession.id,
          assistantId,
          isStreaming: false,
        );
      } else {
        // If SSE socket closed mid-task (background lock / Cloudflare timeout / network switch),
        // poll Hermes server session messages until completion before giving up.
        final recovered = _shouldAttemptRecovery(e)
            ? await _recoverReplyFromServerSession(
                promptText: trimmed,
                sentAtMs: now.millisecondsSinceEpoch,
                workingSessionId: workingSession.id,
                assistantId: assistantId,
                partialText: partialStreamText,
                cancelToken: cancelToken,
              )
            : null;

        if (recovered != null && recovered.trim().isNotEmpty) {
          _updateAssistantMessage(
            workingSession.id,
            assistantId,
            text: recovered,
            isStreaming: false,
          );
          if (!_isViewingSession(workingSession.id)) {
            unawaited(HermesNotificationService.notifyReply(
              sessionId: workingSession.id,
              title: nextTitle,
              body: recovered,
            ));
          }
        } else if (!cancelToken.isCancelled) {
          _updateAssistantMessage(
            workingSession.id,
            assistantId,
            error: e.toString(),
            isStreaming: false,
          );
          state = state.copyWith(error: e.toString());
          if (!_isViewingSession(workingSession.id)) {
            unawaited(HermesNotificationService.notifyReply(
              sessionId: workingSession.id,
              title: '$nextTitle (Error)',
              body: e.toString(),
              isError: true,
            ));
          }
        }
      }
    } finally {
      _cancelToken = null;
      unawaited(HermesNotificationService.stopBackgroundRun());
      state = state.copyWith(isStreaming: false);
      await _persistSessions();
      final finalized =
          state.sessions.where((s) => s.id == workingSession.id).firstOrNull;
      if (finalized != null && !finalized.isCron) {
        unawaited(
            FirebaseSyncService.saveHermesChatHistoryDocument(state.sessions));
      }
    }
  }

  bool _shouldAttemptRecovery(Object e) {
    final msg = e.toString().toLowerCase();
    return msg.contains('connection closed') ||
        msg.contains('connection reset') ||
        msg.contains('socketexception') ||
        msg.contains('timed out') ||
        msg.contains('http 502') ||
        msg.contains('http 504') ||
        msg.contains('connection error');
  }

  Future<String?> _recoverReplyFromServerSession({
    required String promptText,
    required int sentAtMs,
    required String workingSessionId,
    required String assistantId,
    required String partialText,
    required CancelToken cancelToken,
  }) async {
    final normPrompt = promptText.trim().toLowerCase();
    final promptPrefix =
        normPrompt.length > 24 ? normPrompt.substring(0, 24) : normPrompt;
    final minStartedSec = (sentAtMs / 1000.0) - 45.0;
    String? lastSeenReply;
    var stableTicks = 0;

    for (var attempt = 0; attempt < 36; attempt++) {
      if (cancelToken.isCancelled) return null;
      await Future<void>.delayed(const Duration(seconds: 4));
      if (cancelToken.isCancelled) return null;

      try {
        final listRes = await _dio.get<Map<String, dynamic>>(
          '$_baseUrl/api/sessions',
          queryParameters: {'source': 'api_server', 'limit': 8},
          options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
        );
        final list = listRes.data?['data'] as List<dynamic>? ?? const [];
        String? matchedId;
        var matchedEnded = false;

        for (final raw in list.whereType<Map<String, dynamic>>()) {
          final sid = (raw['id'] as String?) ?? '';
          if (sid.isEmpty) continue;
          final startedAt = (raw['started_at'] as num?)?.toDouble() ?? 0.0;
          final lastActive = (raw['last_active'] as num?)?.toDouble() ?? 0.0;
          final preview = ((raw['preview'] as String?) ?? '').trim().toLowerCase();
          final previewMatch = promptPrefix.isNotEmpty &&
              (preview.contains(promptPrefix) || promptPrefix.contains(preview));

          if (previewMatch && lastActive >= minStartedSec) {
            matchedId = sid;
            matchedEnded = raw['ended_at'] != null;
            break;
          }
          if (matchedId == null && startedAt >= minStartedSec) {
            matchedId = sid;
            matchedEnded = raw['ended_at'] != null;
          }
        }

        if (matchedId == null) continue;

        final msgRes = await _dio.get<Map<String, dynamic>>(
          '$_baseUrl/api/sessions/$matchedId/messages',
          options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
        );
        final msgs = msgRes.data?['data'] as List<dynamic>? ?? const [];

        String? latestAssistantText;
        String? latestFinishReason;
        for (final raw in msgs.whereType<Map<String, dynamic>>()) {
          if (raw['role'] == 'assistant') {
            final content = (raw['content'] as String?)?.trim() ?? '';
            if (content.isNotEmpty) {
              latestAssistantText = content;
              latestFinishReason = raw['finish_reason'] as String?;
            }
          }
        }

        if (latestAssistantText != null && latestAssistantText.isNotEmpty) {
          if (latestFinishReason == 'stop' || matchedEnded) {
            return latestAssistantText;
          }
          if (latestAssistantText == lastSeenReply) {
            stableTicks++;
            if (stableTicks >= 3) {
              return latestAssistantText;
            }
          } else {
            lastSeenReply = latestAssistantText;
            stableTicks = 0;
            _updateAssistantMessage(
              workingSessionId,
              assistantId,
              text: latestAssistantText,
              isStreaming: true,
            );
          }
        }
      } catch (_) {}
    }

    return partialText.trim().isNotEmpty ? partialText : lastSeenReply;
  }

  Future<void> regenerateLast() async {
    final session = state.activeSession;
    if (session == null || session.messages.isEmpty || state.isStreaming) return;
    final msgs = [...session.messages];
    if (!msgs.last.isUser) {
      msgs.removeLast();
    }
    if (msgs.isEmpty || !msgs.last.isUser) return;
    final lastUser = msgs.removeLast();
    _replaceSession(session.copyWith(messages: msgs));
    await sendMessage(text: lastUser.text, attachments: lastUser.attachments);
  }

  void _updateAssistantMessage(
    String sessionId,
    String assistantId, {
    String? text,
    bool? isStreaming,
    String? error,
  }) {
    final s = state.sessions.where((e) => e.id == sessionId).firstOrNull;
    if (s == null) return;
    final msgs = s.messages.map((m) {
      if (m.id == assistantId) {
        return m.copyWith(
          text: text,
          isStreaming: isStreaming,
          error: error,
        );
      }
      return m;
    }).toList();
    _replaceSession(
      s.copyWith(messages: msgs, updatedAt: DateTime.now()),
      makeActive: false,
    );
  }

  String _extractStreamDelta(Map<String, dynamic> obj) {
    final choices = obj['choices'] as List<dynamic>?;
    final first = choices?.firstOrNull as Map<String, dynamic>?;
    final delta = first?['delta'] as Map<String, dynamic>?;
    final content = delta?['content'];
    if (content is String) return content;
    final msg = first?['message'] as Map<String, dynamic>?;
    final msgContent = msg?['content'];
    return msgContent is String ? msgContent : '';
  }

  String _extractNonStreamContent(Map<String, dynamic> obj) {
    final choices = obj['choices'] as List<dynamic>?;
    final first = choices?.firstOrNull as Map<String, dynamic>?;
    final msg = first?['message'] as Map<String, dynamic>?;
    final content = msg?['content'];
    if (content is String) return content;
    return '';
  }

  Future<String?> _tryTranscribeAudio(HermesAttachment audio) async {
    try {
      final file = File(audio.path);
      if (!await file.exists()) return null;
      final form = FormData.fromMap({
        'model': 'whisper-1',
        'file': await MultipartFile.fromFile(file.path, filename: audio.name),
      });
      final res = await _dio.post<Map<String, dynamic>>(
        '$_baseUrl/v1/audio/transcriptions',
        data: form,
        options: Options(headers: {'Authorization': 'Bearer $_apiKey'}),
      );
      final text = res.data?['text'] as String?;
      return (text != null && text.trim().isNotEmpty) ? text.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> _buildApiMessages(
    List<HermesMessage> history,
  ) async {
    final result = <Map<String, dynamic>>[];

    for (final msg in history) {
      if (msg.isUser && msg.attachments.isNotEmpty) {
        final parts = <Map<String, dynamic>>[];
        final textBuffer = StringBuffer(msg.text);

        for (final att in msg.attachments) {
          final f = File(att.path);
          final exists = await f.exists();

          if (att.kind == HermesAttachmentKind.image && exists) {
            final bytes = await f.readAsBytes();
            final mime = att.mimeType.startsWith('image/')
                ? att.mimeType
                : 'image/jpeg';
            final b64 = base64Encode(bytes);
            parts.add({
              'type': 'image_url',
              'image_url': {'url': 'data:$mime;base64,$b64'},
            });
          } else if (att.kind == HermesAttachmentKind.audio && exists) {
            final transcript = await _tryTranscribeAudio(att);
            if (transcript != null) {
              if (textBuffer.isNotEmpty) textBuffer.write('\n\n');
              textBuffer.write('[Voice Note Transcript (${att.name})]: $transcript');
            } else {
              final bytes = await f.readAsBytes();
              final ext = att.name.contains('.')
                  ? att.name.split('.').last.toLowerCase()
                  : 'm4a';
              parts.add({
                'type': 'input_audio',
                'input_audio': {
                  'data': base64Encode(bytes),
                  'format': ext,
                },
              });
              if (textBuffer.isNotEmpty) textBuffer.write('\n\n');
              textBuffer.write(
                  '[Attached Audio: ${att.name} (${att.formattedDuration})]');
            }
          } else {
            if (textBuffer.isNotEmpty) textBuffer.write('\n\n');
            if (exists && att.size <= 250 * 1024) {
              try {
                final textContent = utf8.decode(await f.readAsBytes());
                textBuffer.write(
                    '[Attached File: ${att.name} (${Formatters.formatBytes(att.size)})]\n```\n$textContent\n```');
                continue;
              } catch (_) {}
            }
            textBuffer.write(
                '[Attached File: ${att.name} (${Formatters.formatBytes(att.size)}, ${att.mimeType})]');
          }
        }

        final combinedText = textBuffer.toString().trim();
        if (parts.isEmpty) {
          result.add({'role': 'user', 'content': combinedText});
        } else {
          result.add({
            'role': 'user',
            'content': [
              if (combinedText.isNotEmpty)
                {'type': 'text', 'text': combinedText},
              ...parts,
            ],
          });
        }
      } else {
        result.add({'role': msg.role, 'content': msg.text});
      }
    }

    return result;
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _dio.close();
    super.dispose();
  }
}

final hermesProvider =
    StateNotifierProvider<HermesNotifier, HermesState>((ref) {
  return HermesNotifier(ref);
});
