import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/core/services/transfer_notification_service.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/drive/models/drive_models.dart';
import 'package:rexon_home/src/features/drive/services/drive_api_client.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';

@immutable
class DriveState {
  final DriveQuotaInfo? quota;
  final List<DriveFileItem> files;
  final List<DriveBreadcrumb> breadcrumbs;
  final DriveFilterMode filterMode;
  final DriveSortMode sortMode;
  final String searchQuery;
  final String? nextPageToken;
  final bool isLoading;
  final bool isLoadingMore;
  final double? transferProgress;
  final String? transferLabel;
  final int transferBytesSent;
  final int transferBytesTotal;
  final String? error;

  const DriveState({
    this.quota,
    this.files = const [],
    this.breadcrumbs = const [DriveBreadcrumb.root],
    this.filterMode = DriveFilterMode.myDrive,
    this.sortMode = DriveSortMode.foldersFirst,
    this.searchQuery = '',
    this.nextPageToken,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.transferProgress,
    this.transferLabel,
    this.transferBytesSent = 0,
    this.transferBytesTotal = 0,
    this.error,
  });

  String get currentFolderId =>
      breadcrumbs.isNotEmpty ? breadcrumbs.last.id : 'root';

  bool get canGoUp =>
      filterMode == DriveFilterMode.myDrive &&
      searchQuery.trim().isEmpty &&
      breadcrumbs.length > 1;

  bool get isTransferring => transferLabel != null;

  DriveState copyWith({
    DriveQuotaInfo? quota,
    List<DriveFileItem>? files,
    List<DriveBreadcrumb>? breadcrumbs,
    DriveFilterMode? filterMode,
    DriveSortMode? sortMode,
    String? searchQuery,
    String? nextPageToken,
    bool clearNextPageToken = false,
    bool? isLoading,
    bool? isLoadingMore,
    double? transferProgress,
    bool indeterminateTransfer = false,
    bool clearTransfer = false,
    String? transferLabel,
    int? transferBytesSent,
    int? transferBytesTotal,
    String? error,
    bool clearError = false,
  }) {
    return DriveState(
      quota: quota ?? this.quota,
      files: files ?? this.files,
      breadcrumbs: breadcrumbs ?? this.breadcrumbs,
      filterMode: filterMode ?? this.filterMode,
      sortMode: sortMode ?? this.sortMode,
      searchQuery: searchQuery ?? this.searchQuery,
      nextPageToken: clearNextPageToken
          ? null
          : (nextPageToken ?? this.nextPageToken),
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      transferProgress: clearTransfer
          ? null
          : (indeterminateTransfer
              ? null
              : (transferProgress ?? this.transferProgress)),
      transferLabel:
          clearTransfer ? null : (transferLabel ?? this.transferLabel),
      transferBytesSent:
          clearTransfer ? 0 : (transferBytesSent ?? this.transferBytesSent),
      transferBytesTotal:
          clearTransfer ? 0 : (transferBytesTotal ?? this.transferBytesTotal),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DriveNotifier extends StateNotifier<DriveState> {
  final Ref _ref;
  final DriveApiClient _client;
  Timer? _searchDebounce;
  int _refreshGen = 0;

  DriveNotifier(this._ref, {DriveApiClient? client})
      : _client = client ?? DriveApiClient(),
        super(const DriveState()) {
    _bootstrapIfAuthorized();
    _ref.listen<GoogleAuthState>(googleAuthProvider, (prev, next) {
      if (!next.isSignedIn) {
        state = const DriveState();
        return;
      }
      final scopeNewlyGranted =
          !(prev?.hasDriveScope ?? false) && next.hasDriveScope;
      final emailChanged = prev?.effectiveEmail != next.effectiveEmail;
      if (scopeNewlyGranted || (emailChanged && next.hasDriveScope)) {
        unawaited(refresh());
      }
    });
  }

  void _bootstrapIfAuthorized() {
    final auth = _ref.read(googleAuthProvider);
    if (auth.isSignedIn && auth.hasDriveScope) {
      unawaited(refresh());
    }
  }

  Future<Map<String, String>?> _headers({
    bool promptIfUnauthorized = false,
  }) async {
    return _ref
        .read(googleAuthProvider.notifier)
        .getDriveAuthHeaders(promptIfUnauthorized: promptIfUnauthorized);
  }

  Future<bool> authorizeAndLoad() async {
    final ok = await _ref.read(googleAuthProvider.notifier).authorizeDrive();
    if (!ok) return false;
    await refresh(promptIfUnauthorized: true);
    return true;
  }

  Future<void> refresh({bool promptIfUnauthorized = false}) async {
    final auth = _ref.read(googleAuthProvider);
    if (!auth.isSignedIn) {
      if (mounted) state = state.copyWith(isLoading: false, files: const []);
      return;
    }

    final gen = ++_refreshGen;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final headers = await _headers(promptIfUnauthorized: promptIfUnauthorized);
      if (!mounted || gen != _refreshGen) return;
      if (headers == null) {
        state = state.copyWith(isLoading: false);
        return;
      }

      final results = await Future.wait<Object>([
        _client.getAboutQuota(headers),
        _client.listFiles(
          headers,
          folderId: state.currentFolderId,
          filterMode: state.filterMode,
          sortMode: state.sortMode,
          searchQuery: state.searchQuery,
        ),
      ]);
      if (!mounted || gen != _refreshGen) return;

      final quota = results[0] as DriveQuotaInfo;
      final listing = results[1] as DriveListResult;
      state = state.copyWith(
        quota: quota,
        files: listing.files,
        nextPageToken: listing.nextPageToken,
        clearNextPageToken: listing.nextPageToken == null,
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      if (!mounted || gen != _refreshGen) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<void> loadMore() async {
    final token = state.nextPageToken;
    if (token == null || token.isEmpty || state.isLoadingMore) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      final headers = await _headers();
      if (headers == null) {
        state = state.copyWith(isLoadingMore: false);
        return;
      }
      final res = await _client.listFiles(
        headers,
        folderId: state.currentFolderId,
        filterMode: state.filterMode,
        sortMode: state.sortMode,
        searchQuery: state.searchQuery,
        pageToken: token,
      );
      state = state.copyWith(
        files: [...state.files, ...res.files],
        nextPageToken: res.nextPageToken,
        clearNextPageToken: res.nextPageToken == null,
        isLoadingMore: false,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }

  Future<void> openFolder(DriveFileItem folder) async {
    if (!folder.isFolder) return;
    final nextCrumbs = state.filterMode == DriveFilterMode.myDrive
        ? [
            ...state.breadcrumbs,
            DriveBreadcrumb(id: folder.id, name: folder.name),
          ]
        : [
            DriveBreadcrumb.root,
            DriveBreadcrumb(id: folder.id, name: folder.name),
          ];
    state = state.copyWith(
      filterMode: DriveFilterMode.myDrive,
      searchQuery: '',
      breadcrumbs: nextCrumbs,
      clearNextPageToken: true,
    );
    await refresh();
  }

  Future<void> navigateToBreadcrumb(int index) async {
    if (index < 0 || index >= state.breadcrumbs.length) return;
    state = state.copyWith(
      filterMode: DriveFilterMode.myDrive,
      searchQuery: '',
      breadcrumbs: state.breadcrumbs.sublist(0, index + 1),
      clearNextPageToken: true,
    );
    await refresh();
  }

  Future<bool> goUp() async {
    if (!state.canGoUp) return false;
    await navigateToBreadcrumb(state.breadcrumbs.length - 2);
    return true;
  }

  Future<void> setFilterMode(DriveFilterMode mode) async {
    if (state.filterMode == mode && state.searchQuery.isEmpty) return;
    state = state.copyWith(
      filterMode: mode,
      breadcrumbs: mode == DriveFilterMode.myDrive
          ? state.breadcrumbs
          : const [DriveBreadcrumb.root],
      clearNextPageToken: true,
    );
    await refresh();
  }

  Future<void> setSortMode(DriveSortMode mode) async {
    if (state.sortMode == mode) return;
    state = state.copyWith(sortMode: mode, clearNextPageToken: true);
    await refresh();
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query, clearNextPageToken: true);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(refresh());
    });
  }

  Future<DriveFileItem?> createFolder(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return null;
      final parentId = state.filterMode == DriveFilterMode.myDrive
          ? state.currentFolderId
          : 'root';
      final created = await _client.createFolder(
        headers,
        name: trimmed,
        parentId: parentId,
      );
      await refresh();
      return created;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<List<DriveFileItem>> uploadFiles(
    List<File> files, {
    String? folderId,
    List<String>? customNames,
    bool promptIfUnauthorized = true,
  }) async {
    if (files.isEmpty) return const [];
    final headers = await _headers(promptIfUnauthorized: promptIfUnauthorized);
    if (headers == null) {
      throw const DriveApiException(
        'Google Drive permission is required to upload.',
      );
    }

    final targetParent = folderId ??
        (state.filterMode == DriveFilterMode.myDrive
            ? state.currentFolderId
            : 'root');
    final jobId = 'drive_${DateTime.now().microsecondsSinceEpoch}';
    final uploaded = <DriveFileItem>[];
    final totalCount = files.length;

    await TransferNotificationService.startJob(
      id: jobId,
      title: totalCount == 1
          ? 'Uploading to Google Drive'
          : 'Uploading $totalCount files to Google Drive',
      body: 'Preparing upload...',
    );

    try {
      for (var i = 0; i < totalCount; i++) {
        final file = files[i];
        final name = (customNames != null && i < customNames.length)
            ? customNames[i]
            : file.uri.pathSegments.isNotEmpty
                ? file.uri.pathSegments.last
                : 'upload_$i';

        state = state.copyWith(
          transferLabel: totalCount > 1
              ? 'Uploading ${i + 1}/$totalCount: $name'
              : 'Uploading $name',
          indeterminateTransfer: true,
          transferBytesSent: 0,
          transferBytesTotal: 0,
          clearError: true,
        );

        var lastNotifMs = 0;
        final item = await _client.uploadFile(
          headers,
          file: file,
          filename: name,
          parentId: targetParent,
          onProgress: (sent, total) {
            final fileRatio = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
            final overall = (i + fileRatio) / totalCount;
            state = state.copyWith(
              transferProgress: sent > 0 || i > 0 ? overall : null,
              indeterminateTransfer: sent == 0 && i == 0,
              transferBytesSent: sent,
              transferBytesTotal: total,
            );

            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - lastNotifMs > 450 || sent >= total) {
              lastNotifMs = now;
              final pct = (fileRatio * 100).round();
              unawaited(
                TransferNotificationService.updateJob(
                  id: jobId,
                  title: 'Uploading to Google Drive ($pct%)',
                  body: totalCount > 1
                      ? '${i + 1}/$totalCount • $name'
                      : '$name • ${Formatters.formatBytes(sent)} / ${Formatters.formatBytes(total)}',
                  progress: (overall * 100).round(),
                ),
              );
            }
          },
        );
        uploaded.add(item);
      }

      state = state.copyWith(clearTransfer: true);
      await TransferNotificationService.finishJob(
        id: jobId,
        finishTitle: 'Google Drive upload complete',
        finishBody: totalCount == 1
            ? uploaded.first.name
            : '$totalCount files uploaded to Google Drive',
      );
      await refresh();
      return uploaded;
    } catch (e) {
      state = state.copyWith(clearTransfer: true, error: e.toString());
      await TransferNotificationService.finishJob(
        id: jobId,
        finishTitle: 'Google Drive upload failed',
        finishBody: e.toString(),
        isError: true,
      );
      rethrow;
    }
  }

  /// Resolves the device download folder (matching Local Storage / Downloads).
  Future<Directory> _resolveDownloadDirectory() async {
    final localPath = _ref.read(localStorageProvider).currentPath;
    if (localPath.isNotEmpty) {
      final candidate = Directory(localPath);
      if (await candidate.exists()) return candidate;
    }
    if (Platform.isAndroid) {
      final downloads = Directory('/storage/emulated/0/Download');
      if (await downloads.exists()) return downloads;
      final ext = await getExternalStorageDirectory();
      if (ext != null) return ext;
    }
    return getApplicationDocumentsDirectory();
  }

  String _uniquePath(Directory dir, String filename) {
    final cleanName = filename.trim().isEmpty ? 'drive_download' : filename;
    var candidate = File('${dir.path}/$cleanName');
    if (!candidate.existsSync()) return candidate.path;

    final dot = cleanName.lastIndexOf('.');
    final base = dot > 0 ? cleanName.substring(0, dot) : cleanName;
    final ext = dot > 0 ? cleanName.substring(dot) : '';
    var counter = 1;
    while (candidate.existsSync()) {
      candidate = File('${dir.path}/${base}_$counter$ext');
      counter++;
    }
    return candidate.path;
  }

  Future<String?> downloadToLocal(
    DriveFileItem item, {
    DriveExportSpec? exportSpec,
  }) async {
    if (item.isFolder) return null;
    final headers = await _headers(promptIfUnauthorized: true);
    if (headers == null) return null;

    final dir = await _resolveDownloadDirectory();
    final filename = item.localDownloadFilename(exportSpec);
    final savePath = _uniquePath(dir, filename);
    final jobId = 'drive_${DateTime.now().microsecondsSinceEpoch}';

    state = state.copyWith(
      transferLabel: 'Downloading $filename',
      indeterminateTransfer: true,
      transferBytesSent: 0,
      transferBytesTotal: 0,
      clearError: true,
    );

    await TransferNotificationService.startJob(
      id: jobId,
      title: 'Downloading from Google Drive',
      body: filename,
    );

    var lastNotifMs = 0;
    try {
      await _client.downloadFile(
        headers,
        item: item,
        destinationPath: savePath,
        exportSpec: exportSpec,
        onProgress: (received, total) {
          final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          state = state.copyWith(
            transferProgress: ratio,
            indeterminateTransfer: ratio == null,
            transferBytesSent: received,
            transferBytesTotal: total > 0 ? total : 0,
          );
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - lastNotifMs > 450 || (total > 0 && received >= total)) {
            lastNotifMs = now;
            final pct = ratio != null ? (ratio * 100).round() : 0;
            unawaited(
              TransferNotificationService.updateJob(
                id: jobId,
                title: ratio != null
                    ? 'Downloading from Drive ($pct%)'
                    : 'Downloading from Drive',
                body: ratio != null
                    ? '$filename • ${Formatters.formatBytes(received)} / ${Formatters.formatBytes(total)}'
                    : '$filename • ${Formatters.formatBytes(received)}',
                progress: pct,
                indeterminate: ratio == null,
              ),
            );
          }
        },
      );

      state = state.copyWith(clearTransfer: true);
      await TransferNotificationService.finishJob(
        id: jobId,
        finishTitle: 'Downloaded $filename',
        finishBody: 'Saved to ${dir.path}',
      );
      final localCurrent = _ref.read(localStorageProvider).currentPath;
      if (localCurrent.isNotEmpty) {
        unawaited(
          _ref.read(localStorageProvider.notifier).loadDirectory(localCurrent),
        );
      }
      return savePath;
    } catch (e) {
      state = state.copyWith(clearTransfer: true, error: e.toString());
      await TransferNotificationService.finishJob(
        id: jobId,
        finishTitle: 'Drive download failed',
        finishBody: e.toString(),
        isError: true,
      );
      rethrow;
    }
  }

  Future<bool> renameItem(DriveFileItem item, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed == item.name) return false;
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return false;
      final updated = await _client.renameFile(
        headers,
        fileId: item.id,
        newName: trimmed,
      );
      state = state.copyWith(
        files: [
          for (final f in state.files) f.id == item.id ? updated : f,
        ],
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> toggleStar(DriveFileItem item) async {
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return false;
      final updated = await _client.setStarred(
        headers,
        fileId: item.id,
        starred: !item.starred,
      );
      final updatedList = state.filterMode == DriveFilterMode.starred &&
              !updated.starred
          ? state.files.where((f) => f.id != item.id).toList()
          : [for (final f in state.files) f.id == item.id ? updated : f];
      state = state.copyWith(files: updatedList);
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> moveToTrash(DriveFileItem item) async {
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return false;
      await _client.setTrashed(headers, fileId: item.id, trashed: true);
      state = state.copyWith(
        files: state.files.where((f) => f.id != item.id).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> restoreFromTrash(DriveFileItem item) async {
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return false;
      await _client.setTrashed(headers, fileId: item.id, trashed: false);
      state = state.copyWith(
        files: state.files.where((f) => f.id != item.id).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> deletePermanently(DriveFileItem item) async {
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return false;
      await _client.deletePermanently(headers, fileId: item.id);
      state = state.copyWith(
        files: state.files.where((f) => f.id != item.id).toList(),
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<String?> createPublicShareLink(DriveFileItem item) async {
    try {
      final headers = await _headers(promptIfUnauthorized: true);
      if (headers == null) return null;
      final url = await _client.enableAnyoneShareLink(headers, item: item);
      state = state.copyWith(
        files: [
          for (final f in state.files)
            f.id == item.id ? f.copyWith(shared: true, webViewLink: url) : f,
        ],
      );
      return url;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  /// Helper used by Android share handler to list top-level folders cleanly.
  Future<List<DriveFileItem>> fetchUploadTargetFolders() async {
    final headers = await _headers(promptIfUnauthorized: true);
    if (headers == null) return const [];
    final res = await _client.listFiles(
      headers,
      folderId: 'root',
      filterMode: DriveFilterMode.myDrive,
      sortMode: DriveSortMode.nameAz,
      pageSize: 40,
    );
    return res.files.where((f) => f.isFolder).toList();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _client.close();
    super.dispose();
  }
}

final driveProvider = StateNotifierProvider<DriveNotifier, DriveState>((ref) {
  return DriveNotifier(ref);
});
