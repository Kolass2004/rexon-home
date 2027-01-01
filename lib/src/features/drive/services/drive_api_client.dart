import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:mime/mime.dart';
import 'package:rexon_home/src/features/drive/models/drive_models.dart';

class DriveListResult {
  final List<DriveFileItem> files;
  final String? nextPageToken;

  const DriveListResult({
    required this.files,
    this.nextPageToken,
  });
}

class DriveApiException implements Exception {
  final String message;
  final int? statusCode;

  const DriveApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class DriveApiClient {
  static const String _baseV3 = 'https://www.googleapis.com/drive/v3';
  static const String _uploadV3 = 'https://www.googleapis.com/upload/drive/v3';

  static const String _fileFields =
      'id,name,mimeType,size,modifiedTime,createdTime,parents,starred,trashed,shared,webViewLink,webContentLink,thumbnailLink,owners(displayName,emailAddress)';

  final Dio _dio;

  DriveApiClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 5),
                sendTimeout: const Duration(minutes: 10),
              ),
            );

  void close() => _dio.close();

  String _extractError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map<String, dynamic>) {
        final err = data['error'];
        if (err is Map<String, dynamic>) {
          final msg = err['message'] as String?;
          if (msg != null && msg.isNotEmpty) return msg;
        }
      }
      final code = error.response?.statusCode;
      if (code == 401 || code == 403) {
        return 'Google Drive permission expired or missing ($code). Please re-authorize Drive access.';
      }
      if (code != null) {
        return 'Google Drive request failed (HTTP $code).';
      }
      return error.message ?? 'Network error communicating with Google Drive.';
    }
    return error.toString();
  }

  Future<DriveQuotaInfo> getAboutQuota(Map<String, String> headers) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_baseV3/about',
        queryParameters: const {
          'fields':
              'user(displayName,emailAddress,photoLink),storageQuota(limit,usage,usageInDrive,usageInDriveTrash)',
        },
        options: Options(headers: headers),
      );
      return DriveQuotaInfo.fromAboutJson(res.data ?? const {});
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  Future<DriveListResult> listFiles(
    Map<String, String> headers, {
    String folderId = 'root',
    DriveFilterMode filterMode = DriveFilterMode.myDrive,
    DriveSortMode sortMode = DriveSortMode.foldersFirst,
    String searchQuery = '',
    String? pageToken,
    int pageSize = 60,
  }) async {
    final trimmedQuery = searchQuery.trim();
    final qParts = <String>[];

    if (trimmedQuery.isNotEmpty) {
      final escaped =
          trimmedQuery.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
      qParts.add("name contains '$escaped'");
      if (filterMode == DriveFilterMode.trash) {
        qParts.add('trashed = true');
      } else {
        qParts.add('trashed = false');
      }
    } else {
      switch (filterMode) {
        case DriveFilterMode.myDrive:
          qParts.add("'$folderId' in parents and trashed = false");
        case DriveFilterMode.allFiles:
          qParts.add('trashed = false');
        case DriveFilterMode.starred:
          qParts.add('starred = true and trashed = false');
        case DriveFilterMode.sharedWithMe:
          qParts.add('sharedWithMe = true and trashed = false');
        case DriveFilterMode.recent:
          qParts.add("trashed = false and mimeType != '$kDriveFolderMime'");
        case DriveFilterMode.trash:
          qParts.add('trashed = true');
      }
    }

    final orderBy = switch (sortMode) {
      DriveSortMode.foldersFirst =>
        filterMode == DriveFilterMode.recent ? 'modifiedTime desc' : 'folder,name_natural',
      DriveSortMode.modifiedNewest => 'modifiedTime desc',
      DriveSortMode.nameAz => 'name_natural',
      DriveSortMode.largestFirst => 'quotaBytesUsed desc',
    };

    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '$_baseV3/files',
        queryParameters: <String, dynamic>{
          'q': qParts.join(' and '),
          'orderBy': orderBy,
          'pageSize': pageSize,
          'fields': 'nextPageToken,files($_fileFields)',
          'supportsAllDrives': 'true',
          'includeItemsFromAllDrives': 'true',
          if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        },
        options: Options(headers: headers),
      );
      final data = res.data ?? const <String, dynamic>{};
      final rawFiles = data['files'] as List<dynamic>? ?? const [];
      return DriveListResult(
        files: rawFiles
            .whereType<Map<String, dynamic>>()
            .map(DriveFileItem.fromJson)
            .toList(),
        nextPageToken: data['nextPageToken'] as String?,
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  Future<DriveFileItem> createFolder(
    Map<String, String> headers, {
    required String name,
    String parentId = 'root',
  }) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '$_baseV3/files',
        queryParameters: const {
          'fields': _fileFields,
          'supportsAllDrives': 'true',
        },
        data: <String, dynamic>{
          'name': name.trim(),
          'mimeType': kDriveFolderMime,
          if (parentId.isNotEmpty) 'parents': <String>[parentId],
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
      return DriveFileItem.fromJson(res.data ?? const <String, dynamic>{});
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  /// Uploads a local file into [parentId] using resumable streaming upload.
  Future<DriveFileItem> uploadFile(
    Map<String, String> headers, {
    required File file,
    required String filename,
    String? mimeType,
    String parentId = 'root',
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final resolvedMime =
        mimeType ?? lookupMimeType(filename) ?? 'application/octet-stream';
    final fileSize = await file.length();

    if (fileSize == 0) {
      // Create empty file via metadata endpoint cleanly.
      try {
        final res = await _dio.post<Map<String, dynamic>>(
          '$_baseV3/files',
          queryParameters: const {
            'fields': _fileFields,
            'supportsAllDrives': 'true',
          },
          data: <String, dynamic>{
            'name': filename,
            'mimeType': resolvedMime,
            if (parentId.isNotEmpty) 'parents': <String>[parentId],
          },
          options: Options(
            headers: {
              ...headers,
              'Content-Type': 'application/json; charset=UTF-8',
            },
          ),
        );
        onProgress?.call(0, 0);
        return DriveFileItem.fromJson(res.data ?? const {});
      } catch (e) {
        final code = e is DioException ? e.response?.statusCode : null;
        throw DriveApiException(_extractError(e), statusCode: code);
      }
    }

    try {
      final initRes = await _dio.post<dynamic>(
        '$_uploadV3/files',
        queryParameters: const {
          'uploadType': 'resumable',
          'fields': _fileFields,
          'supportsAllDrives': 'true',
        },
        data: jsonEncode(<String, dynamic>{
          'name': filename,
          if (parentId.isNotEmpty) 'parents': <String>[parentId],
        }),
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
            'X-Upload-Content-Type': resolvedMime,
            'X-Upload-Content-Length': '$fileSize',
          },
          responseType: ResponseType.plain,
        ),
        cancelToken: cancelToken,
      );

      final uploadUrl = initRes.headers.value('location');
      if (uploadUrl == null || uploadUrl.isEmpty) {
        throw const DriveApiException(
          'Google Drive did not return a resumable upload session URL.',
        );
      }

      var streamedBytes = 0;
      var lastEmitMs = 0;
      onProgress?.call(0, fileSize);

      final progressStream = file.openRead().map((chunk) {
        streamedBytes += chunk.length;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - lastEmitMs >= 80 || streamedBytes >= fileSize) {
          lastEmitMs = now;
          onProgress?.call(streamedBytes.clamp(0, fileSize), fileSize);
        }
        return chunk;
      });

      final putRes = await _dio.put<Map<String, dynamic>>(
        uploadUrl,
        data: progressStream,
        cancelToken: cancelToken,
        onSendProgress: (sent, total) {
          final reported = sent > streamedBytes ? sent : streamedBytes;
          onProgress?.call(
            reported.clamp(0, total > 0 ? total : fileSize),
            total > 0 ? total : fileSize,
          );
        },
        options: Options(
          headers: <String, dynamic>{
            Headers.contentLengthHeader: fileSize,
            Headers.contentTypeHeader: resolvedMime,
          },
        ),
      );
      onProgress?.call(fileSize, fileSize);
      return DriveFileItem.fromJson(putRes.data ?? const <String, dynamic>{});
    } catch (e) {
      if (e is DriveApiException) rethrow;
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  /// Downloads binary files or exports Google Workspace Docs directly to [destinationPath].
  Future<void> downloadFile(
    Map<String, String> headers, {
    required DriveFileItem item,
    required String destinationPath,
    DriveExportSpec? exportSpec,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    try {
      if (item.isGoogleWorkspaceDoc) {
        final spec = exportSpec ?? item.defaultExportSpec;
        if (spec == null) {
          throw const DriveApiException(
            'This Google Workspace item type cannot be exported directly.',
          );
        }
        await _dio.download(
          '$_baseV3/files/${item.id}/export',
          destinationPath,
          queryParameters: {'mimeType': spec.exportMimeType},
          options: Options(headers: headers),
          cancelToken: cancelToken,
          onReceiveProgress: onProgress,
        );
      } else {
        await _dio.download(
          '$_baseV3/files/${item.id}',
          destinationPath,
          queryParameters: const {
            'alt': 'media',
            'supportsAllDrives': 'true',
          },
          options: Options(headers: headers),
          cancelToken: cancelToken,
          onReceiveProgress: onProgress,
        );
      }
    } catch (e) {
      if (e is DriveApiException) rethrow;
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  Future<DriveFileItem> renameFile(
    Map<String, String> headers, {
    required String fileId,
    required String newName,
  }) async {
    return _patchMetadata(headers, fileId: fileId, body: {'name': newName.trim()});
  }

  Future<DriveFileItem> setStarred(
    Map<String, String> headers, {
    required String fileId,
    required bool starred,
  }) async {
    return _patchMetadata(headers, fileId: fileId, body: {'starred': starred});
  }

  Future<DriveFileItem> setTrashed(
    Map<String, String> headers, {
    required String fileId,
    required bool trashed,
  }) async {
    return _patchMetadata(headers, fileId: fileId, body: {'trashed': trashed});
  }

  Future<DriveFileItem> _patchMetadata(
    Map<String, String> headers, {
    required String fileId,
    required Map<String, dynamic> body,
  }) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(
        '$_baseV3/files/$fileId',
        queryParameters: const {
          'fields': _fileFields,
          'supportsAllDrives': 'true',
        },
        data: body,
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
      return DriveFileItem.fromJson(res.data ?? const <String, dynamic>{});
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  Future<void> deletePermanently(
    Map<String, String> headers, {
    required String fileId,
  }) async {
    try {
      await _dio.delete<void>(
        '$_baseV3/files/$fileId',
        queryParameters: const {'supportsAllDrives': 'true'},
        options: Options(headers: headers),
      );
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }

  /// Grants anyone-with-link reader access and returns a direct shareable URL.
  Future<String> enableAnyoneShareLink(
    Map<String, String> headers, {
    required DriveFileItem item,
  }) async {
    try {
      await _dio.post<Map<String, dynamic>>(
        '$_baseV3/files/${item.id}/permissions',
        queryParameters: const {'supportsAllDrives': 'true'},
        data: const <String, dynamic>{
          'role': 'reader',
          'type': 'anyone',
        },
        options: Options(
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json; charset=UTF-8',
          },
        ),
      );
      final metaRes = await _dio.get<Map<String, dynamic>>(
        '$_baseV3/files/${item.id}',
        queryParameters: const {
          'fields': 'webViewLink,shared',
          'supportsAllDrives': 'true',
        },
        options: Options(headers: headers),
      );
      final link = metaRes.data?['webViewLink'] as String?;
      return link ?? item.directShareUrl;
    } catch (e) {
      final code = e is DioException ? e.response?.statusCode : null;
      throw DriveApiException(_extractError(e), statusCode: code);
    }
  }
}

