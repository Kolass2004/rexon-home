import 'dart:io';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/transfer_notification_service.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/cloud/services/cloud_api_client.dart';

class CloudState {
  final CloudAuthMode authMode;
  final CloudUser? user;
  final String? sessionCookie;
  final String? apiKey;
  final List<CloudFileItem> files;
  final int totalCount;
  final int totalBytes;
  final CloudStorageSummary? summary;
  final List<CloudUploadTask> uploads;
  final String query;
  final String visibilityFilter; // all, public, private
  final bool isInitializing;
  final bool isLoading;
  final String? error;

  const CloudState({
    this.authMode = CloudAuthMode.none,
    this.user,
    this.sessionCookie,
    this.apiKey,
    this.files = const [],
    this.totalCount = 0,
    this.totalBytes = 0,
    this.summary,
    this.uploads = const [],
    this.query = '',
    this.visibilityFilter = 'all',
    this.isInitializing = true,
    this.isLoading = false,
    this.error,
  });

  bool get isAuthenticated => authMode != CloudAuthMode.none;

  CloudUploadTask? get activeUpload =>
      uploads.where((u) => !u.isComplete).firstOrNull;

  List<CloudFileItem> get filteredFiles {
    final q = query.trim().toLowerCase();
    return files.where((f) {
      if (visibilityFilter == 'public' && !f.isPublic) return false;
      if (visibilityFilter == 'private' && f.isPublic) return false;
      if (q.isNotEmpty &&
          !f.filename.toLowerCase().contains(q) &&
          !f.slug.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  CloudState copyWith({
    CloudAuthMode? authMode,
    CloudUser? user,
    bool clearUser = false,
    String? sessionCookie,
    bool clearSession = false,
    String? apiKey,
    bool clearApiKey = false,
    List<CloudFileItem>? files,
    int? totalCount,
    int? totalBytes,
    CloudStorageSummary? summary,
    bool clearSummary = false,
    List<CloudUploadTask>? uploads,
    String? query,
    String? visibilityFilter,
    bool? isInitializing,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) {
    return CloudState(
      authMode: authMode ?? this.authMode,
      user: clearUser ? null : (user ?? this.user),
      sessionCookie:
          clearSession ? null : (sessionCookie ?? this.sessionCookie),
      apiKey: clearApiKey ? null : (apiKey ?? this.apiKey),
      files: files ?? this.files,
      totalCount: totalCount ?? this.totalCount,
      totalBytes: totalBytes ?? this.totalBytes,
      summary: clearSummary ? null : (summary ?? this.summary),
      uploads: uploads ?? this.uploads,
      query: query ?? this.query,
      visibilityFilter: visibilityFilter ?? this.visibilityFilter,
      isInitializing: isInitializing ?? this.isInitializing,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class CloudNotifier extends StateNotifier<CloudState> {
  static const _storage = FlutterSecureStorage();
  static const _keyMode = 'rexon_cloud_auth_mode';
  static const _keySession = 'rexon_cloud_session_cookie';
  static const _keyApiKey = 'rexon_cloud_api_key';
  static const _keySignedOut = 'rexon_cloud_signed_out';
  static const _defaultApiKey = String.fromEnvironment(
    'REXON_CLOUD_API_KEY',
    defaultValue: 'rc_live_7d83a5160dba66d04c9983a688a58f31d706c58197890206',
  );

  final CloudApiClient _client = CloudApiClient();
  String _baseUrl = 'https://cloud.rexonspace.in';

  CloudNotifier() : super(const CloudState()) {
    _restoreAuth();
  }

  void setBaseUrl(String baseUrl) {
    final changed = _baseUrl != baseUrl;
    _baseUrl = baseUrl;
    if (changed && state.isAuthenticated) {
      refreshAll();
    }
  }

  Future<void> _restoreAuth() async {
    try {
      final modeStr = await _storage.read(key: _keyMode);
      final session = await _storage.read(key: _keySession);
      final apiKey = await _storage.read(key: _keyApiKey);
      final signedOut = await _storage.read(key: _keySignedOut);

      if (modeStr == 'session' && session != null && session.isNotEmpty) {
        final user = await _client.fetchMe(
          baseUrl: _baseUrl,
          sessionCookie: session,
        );
        state = state.copyWith(
          authMode: CloudAuthMode.session,
          sessionCookie: session,
          user: user,
          isInitializing: false,
        );
        await refreshAll();
        return;
      }

      if (modeStr == 'apiKey' && apiKey != null && apiKey.isNotEmpty) {
        state = state.copyWith(
          authMode: CloudAuthMode.apiKey,
          apiKey: apiKey,
          isInitializing: false,
        );
        await refreshAll();
        return;
      }

      if (signedOut != 'true' && _defaultApiKey.isNotEmpty) {
        await _storage.write(key: _keyMode, value: 'apiKey');
        await _storage.write(key: _keyApiKey, value: _defaultApiKey);
        state = state.copyWith(
          authMode: CloudAuthMode.apiKey,
          apiKey: _defaultApiKey,
          isInitializing: false,
        );
        await refreshAll();
        return;
      }
    } catch (_) {
      // Clear stale auth on 401
      await _clearPersistedAuth();
    }
    state = state.copyWith(
      authMode: CloudAuthMode.none,
      isInitializing: false,
    );
  }

  Future<void> _clearPersistedAuth() async {
    await _storage.delete(key: _keyMode);
    await _storage.delete(key: _keySession);
    await _storage.delete(key: _keyApiKey);
  }

  Future<void> signInWithCredentials({
    required String email,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final result = await _client.login(
        baseUrl: _baseUrl,
        email: email,
        password: password,
      );
      await _storage.write(key: _keyMode, value: 'session');
      await _storage.write(key: _keySession, value: result.sessionCookie);
      await _storage.delete(key: _keyApiKey);
      await _storage.delete(key: _keySignedOut);

      state = state.copyWith(
        authMode: CloudAuthMode.session,
        user: result.user,
        sessionCookie: result.sessionCookie,
        clearApiKey: true,
        isLoading: false,
        clearError: true,
      );
      await refreshAll();
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> signInWithApiKey(String rawKey) async {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      throw const CloudApiException('Enter a valid API key.');
    }
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final res = await _client.listFiles(
        baseUrl: _baseUrl,
        mode: CloudAuthMode.apiKey,
        apiKey: trimmed,
      );
      await _storage.write(key: _keyMode, value: 'apiKey');
      await _storage.write(key: _keyApiKey, value: trimmed);
      await _storage.delete(key: _keySession);
      await _storage.delete(key: _keySignedOut);

      state = state.copyWith(
        authMode: CloudAuthMode.apiKey,
        apiKey: trimmed,
        clearUser: true,
        clearSession: true,
        clearSummary: true,
        files: res.files,
        totalCount: res.totalCount,
        totalBytes: res.totalBytes,
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> signOut() async {
    if (state.authMode == CloudAuthMode.session &&
        state.sessionCookie != null) {
      await _client.logout(
        baseUrl: _baseUrl,
        sessionCookie: state.sessionCookie!,
      );
    }
    await _clearPersistedAuth();
    await _storage.write(key: _keySignedOut, value: 'true');
    state = const CloudState(isInitializing: false);
  }

  Future<void> refreshAll() async {
    if (!state.isAuthenticated) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final filesFuture = _client.listFiles(
        baseUrl: _baseUrl,
        mode: state.authMode,
        sessionCookie: state.sessionCookie,
        apiKey: state.apiKey,
      );
      final summaryFuture = state.authMode == CloudAuthMode.session &&
              state.sessionCookie != null
          ? _client.fetchStorageSummary(
              baseUrl: _baseUrl,
              sessionCookie: state.sessionCookie!,
            )
          : Future<CloudStorageSummary?>.value(null);

      final filesRes = await filesFuture;
      final summaryRes = await summaryFuture;

      state = state.copyWith(
        files: filesRes.files,
        totalCount: filesRes.totalCount,
        totalBytes: filesRes.totalBytes,
        summary: summaryRes,
        isLoading: false,
        clearError: true,
      );
    } on CloudApiException catch (e) {
      if (e.statusCode == 401) {
        await signOut();
        state = state.copyWith(error: 'Session expired. Please sign in again.');
        return;
      }
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }

  void setQuery(String q) => state = state.copyWith(query: q);

  void setVisibilityFilter(String vis) =>
      state = state.copyWith(visibilityFilter: vis);

  Future<CloudFileItem> uploadLocalFile({
    required File file,
    required String filename,
    required bool isPublic,
    String customSlug = '',
  }) async {
    final size = await file.length();
    final taskId = '${DateTime.now().millisecondsSinceEpoch}_$filename';
    final mimeType =
        lookupMimeType(filename) ?? 'application/octet-stream';

    final newTask = CloudUploadTask(
      id: taskId,
      filename: filename,
      size: size,
    );
    state = state.copyWith(uploads: [newTask, ...state.uploads.take(4)]);

    await TransferNotificationService.startJob(
      id: taskId,
      title: 'Cloud Upload: $filename',
      body: 'Starting (${Formatters.formatBytes(size)})...',
    );

    void updateTask(CloudUploadTask Function(CloudUploadTask) fn) {
      state = state.copyWith(
        uploads: state.uploads.map((t) => t.id == taskId ? fn(t) : t).toList(),
      );
    }

    try {
      final created = await _client.uploadFile(
        baseUrl: _baseUrl,
        mode: state.authMode,
        sessionCookie: state.sessionCookie,
        apiKey: state.apiKey,
        file: file,
        filename: filename,
        contentType: mimeType,
        isPublic: isPublic,
        customSlug: customSlug,
        onProgress: (sent, total) {
          if (total > 0) {
            final ratio = (sent / total).clamp(0.0, 1.0);
            updateTask(
              (t) => t.copyWith(
                sentBytes: sent,
                progress: sent > 0 ? ratio : null,
                indeterminate: sent == 0,
              ),
            );
            final pct = (ratio * 100).round().clamp(0, 100);
            TransferNotificationService.updateJob(
              id: taskId,
              title: 'Cloud Upload: $filename ($pct%)',
              body:
                  '${Formatters.formatBytes(sent)} / ${Formatters.formatBytes(total)}',
              progress: pct,
            );
          }
        },
      );

      updateTask(
        (t) => t.copyWith(sentBytes: size, progress: 1.0, isComplete: true),
      );
      await TransferNotificationService.finishJob(
        id: taskId,
        finishTitle: 'Cloud Upload Complete',
        finishBody: '${created.filename} (/${created.slug})',
      );
      await refreshAll();
      return created;
    } catch (e) {
      updateTask((t) => t.copyWith(isComplete: true, error: e.toString()));
      await TransferNotificationService.finishJob(
        id: taskId,
        finishTitle: 'Cloud Upload Failed: $filename',
        finishBody: e.toString(),
        isError: true,
      );
      rethrow;
    }
  }

  Future<void> toggleVisibility(CloudFileItem item) async {
    final updated = await _client.updateFile(
      baseUrl: _baseUrl,
      mode: state.authMode,
      sessionCookie: state.sessionCookie,
      apiKey: state.apiKey,
      idOrSlug: state.authMode == CloudAuthMode.apiKey ? item.slug : item.id,
      isPublic: !item.isPublic,
    );
    state = state.copyWith(
      files: state.files.map((f) => f.id == item.id ? updated : f).toList(),
    );
  }

  Future<void> renameAndEditSlug({
    required CloudFileItem item,
    required String filename,
    required String slug,
  }) async {
    final updated = await _client.updateFile(
      baseUrl: _baseUrl,
      mode: state.authMode,
      sessionCookie: state.sessionCookie,
      apiKey: state.apiKey,
      idOrSlug: state.authMode == CloudAuthMode.apiKey ? item.slug : item.id,
      filename: filename,
      slug: slug,
    );
    state = state.copyWith(
      files: state.files.map((f) => f.id == item.id ? updated : f).toList(),
    );
  }

  Future<void> deleteFile(CloudFileItem item) async {
    await _client.deleteFile(
      baseUrl: _baseUrl,
      mode: state.authMode,
      sessionCookie: state.sessionCookie,
      apiKey: state.apiKey,
      idOrSlug: state.authMode == CloudAuthMode.apiKey ? item.slug : item.id,
    );
    await refreshAll();
  }

  Future<String> downloadToDevice(
    CloudFileItem item, {
    void Function(int received, int total)? onProgress,
  }) async {
    Directory? dir;
    if (Platform.isAndroid) {
      dir = Directory('/storage/emulated/0/Download');
      if (!await dir.exists()) {
        dir = await getExternalStorageDirectory();
      }
    } else {
      dir = await getApplicationDocumentsDirectory();
    }
    dir ??= await getApplicationDocumentsDirectory();

    final safeName = Formatters.sanitizePathSegment(item.filename);
    final savePath = '${dir.path}/$safeName';
    if (!Formatters.isPathWithin(dir.path, savePath)) {
      throw const CloudApiException('Unsafe destination filename.');
    }

    await _client.downloadFile(
      url: item.resolvedDownloadUrl(_baseUrl),
      savePath: savePath,
      mode: state.authMode,
      sessionCookie: state.sessionCookie,
      apiKey: state.apiKey,
      onProgress: onProgress,
    );
    return savePath;
  }

  Future<List<CloudApiKeyItem>> listApiKeys() async {
    if (state.authMode != CloudAuthMode.session ||
        state.sessionCookie == null) {
      throw const CloudApiException(
          'Sign in with email & password to manage API keys.');
    }
    return _client.listApiKeys(
      baseUrl: _baseUrl,
      sessionCookie: state.sessionCookie!,
    );
  }

  Future<({String rawKey, CloudApiKeyItem key})> createApiKey({
    required String name,
    int? expiresInDays,
  }) async {
    if (state.authMode != CloudAuthMode.session ||
        state.sessionCookie == null) {
      throw const CloudApiException(
          'Sign in with email & password to create API keys.');
    }
    return _client.createApiKey(
      baseUrl: _baseUrl,
      sessionCookie: state.sessionCookie!,
      name: name,
      expiresInDays: expiresInDays,
    );
  }

  Future<void> revokeApiKey(String id) async {
    if (state.authMode != CloudAuthMode.session ||
        state.sessionCookie == null) {
      return;
    }
    await _client.revokeApiKey(
      baseUrl: _baseUrl,
      sessionCookie: state.sessionCookie!,
      id: id,
    );
  }

  @override
  void dispose() {
    _client.dispose();
    super.dispose();
  }
}

final cloudProvider = StateNotifierProvider<CloudNotifier, CloudState>((ref) {
  final notifier = CloudNotifier();
  ref.listen<AppSettings>(settingsProvider, (prev, next) {
    notifier.setBaseUrl(next.normalizedCloudUrl);
  }, fireImmediately: true);
  return notifier;
});

