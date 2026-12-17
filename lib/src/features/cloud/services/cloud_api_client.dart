import 'dart:io';
import 'package:dio/dio.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';

class CloudApiException implements Exception {
  final String message;
  final int? statusCode;

  const CloudApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class CloudApiClient {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(minutes: 5),
    sendTimeout: const Duration(minutes: 10),
    validateStatus: (status) => status != null && status < 500,
  ));

  String _extractError(dynamic data, int? statusCode) {
    if (data is Map<String, dynamic> && data['error'] is String) {
      return data['error'] as String;
    }
    return 'Request failed (HTTP ${statusCode ?? 'unknown'})';
  }

  Map<String, String> _authHeaders({
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
  }) {
    if (mode == CloudAuthMode.apiKey && apiKey != null && apiKey.isNotEmpty) {
      return {'Authorization': 'Bearer $apiKey'};
    }
    if (mode == CloudAuthMode.session &&
        sessionCookie != null &&
        sessionCookie.isNotEmpty) {
      return {'Cookie': 'rexon_session=$sessionCookie'};
    }
    return {};
  }

  Future<({CloudUser user, String sessionCookie})> login({
    required String baseUrl,
    required String email,
    required String password,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '$baseUrl/api/auth/login',
      data: {'email': email, 'password': password},
    );

    if (res.statusCode != 200 || res.data == null) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }

    final setCookies = res.headers['set-cookie'] ?? const [];
    String? token;
    for (final header in setCookies) {
      final match = RegExp(r'rexon_session=([^;]+)').firstMatch(header);
      if (match != null) {
        token = match.group(1);
        break;
      }
    }
    if (token == null || token.isEmpty) {
      throw const CloudApiException(
        'Login succeeded but server did not return a session cookie.',
      );
    }

    final userMap = res.data!['user'] as Map<String, dynamic>?;
    if (userMap == null) {
      throw const CloudApiException('Invalid login response payload.');
    }

    return (user: CloudUser.fromJson(userMap), sessionCookie: token);
  }

  Future<CloudUser?> fetchMe({
    required String baseUrl,
    required String sessionCookie,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/api/auth/me',
      options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
    );
    if (res.statusCode == 200 && res.data?['user'] is Map<String, dynamic>) {
      return CloudUser.fromJson(res.data!['user'] as Map<String, dynamic>);
    }
    if (res.statusCode == 401) {
      throw const CloudApiException('Session expired', statusCode: 401);
    }
    return null;
  }

  Future<void> logout({
    required String baseUrl,
    required String sessionCookie,
  }) async {
    try {
      await _dio.post(
        '$baseUrl/api/auth/logout',
        options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
      );
    } catch (_) {}
  }

  Future<({List<CloudFileItem> files, int totalCount, int totalBytes})>
      listFiles({
    required String baseUrl,
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
    String query = '',
    String visibility = 'all',
  }) async {
    final headers = _authHeaders(
      mode: mode,
      sessionCookie: sessionCookie,
      apiKey: apiKey,
    );

    final path = mode == CloudAuthMode.apiKey
        ? '$baseUrl/api/v1/files'
        : '$baseUrl/api/files';

    final res = await _dio.get<Map<String, dynamic>>(
      path,
      queryParameters: {
        if (query.trim().isNotEmpty) 'q': query.trim(),
        if (visibility != 'all') 'visibility': visibility,
        if (mode == CloudAuthMode.apiKey) 'limit': 100,
      },
      options: Options(headers: headers),
    );

    if (res.statusCode != 200 || res.data == null) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }

    final data = res.data!;
    final rawFiles = (data['files'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CloudFileItem.fromJson)
        .toList();

    int totalCount = rawFiles.length;
    int totalBytes = 0;

    if (data['summary'] is Map<String, dynamic>) {
      final summary = data['summary'] as Map<String, dynamic>;
      totalCount = (summary['totalCount'] as num?)?.toInt() ?? totalCount;
      totalBytes = (summary['totalBytes'] as num?)?.toInt() ?? 0;
    } else {
      totalCount = (data['totalCount'] as num?)?.toInt() ?? totalCount;
      totalBytes = (data['totalBytes'] as num?)?.toInt() ?? 0;
    }

    return (files: rawFiles, totalCount: totalCount, totalBytes: totalBytes);
  }

  Future<CloudStorageSummary?> fetchStorageSummary({
    required String baseUrl,
    required String sessionCookie,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/api/storage',
      options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
    );
    if (res.statusCode == 200 && res.data != null) {
      return CloudStorageSummary.fromJson(res.data!);
    }
    return null;
  }

  Future<CloudFileItem> uploadFile({
    required String baseUrl,
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
    required File file,
    required String filename,
    required String contentType,
    required bool isPublic,
    String customSlug = '',
    void Function(int sent, int total)? onProgress,
  }) async {
    final headers = _authHeaders(
      mode: mode,
      sessionCookie: sessionCookie,
      apiKey: apiKey,
    );
    final fileSize = await file.length();

    final presignPath = mode == CloudAuthMode.apiKey
        ? '$baseUrl/api/v1/upload/presign'
        : '$baseUrl/api/files/presign';
    final completePath = mode == CloudAuthMode.apiKey
        ? '$baseUrl/api/v1/upload/complete'
        : '$baseUrl/api/files/complete';

    final presignRes = await _dio.post<Map<String, dynamic>>(
      presignPath,
      data: {
        'filename': filename,
        'contentType': contentType,
        'size': fileSize,
        'isPublic': isPublic,
        if (mode == CloudAuthMode.apiKey)
          'visibility': isPublic ? 'public' : 'private',
        if (customSlug.trim().isNotEmpty)
          (mode == CloudAuthMode.apiKey ? 'slug' : 'customSlug'):
              customSlug.trim(),
      },
      options: Options(headers: headers),
    );

    if (presignRes.statusCode != 200 || presignRes.data == null) {
      throw CloudApiException(
        _extractError(presignRes.data, presignRes.statusCode),
        statusCode: presignRes.statusCode,
      );
    }

    final presign = presignRes.data!;
    final uploadUrl = presign['uploadUrl'] as String;
    final r2Key = presign['r2Key'] as String;
    final assignedSlug = presign['slug'] as String;

    // Direct PUT to Cloudflare R2 presigned URL with guaranteed chunk progress.
    var streamedBytes = 0;
    var lastEmitMs = 0;
    onProgress?.call(0, fileSize);

    final Stream<List<int>> bodyStream = fileSize == 0
        ? const Stream<List<int>>.empty()
        : file.openRead().map((chunk) {
            streamedBytes += chunk.length;
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - lastEmitMs >= 80 || streamedBytes >= fileSize) {
              lastEmitMs = now;
              onProgress?.call(streamedBytes.clamp(0, fileSize), fileSize);
            }
            return chunk;
          });

    final putRes = await _dio.put(
      uploadUrl,
      data: bodyStream,
      options: Options(
        headers: {
          Headers.contentTypeHeader: contentType,
          Headers.contentLengthHeader: fileSize,
        },
        validateStatus: (s) => s != null && s < 500,
      ),
      onSendProgress: (sent, total) {
        final effectiveTotal = total > 0 ? total : fileSize;
        final reported = sent > streamedBytes ? sent : streamedBytes;
        onProgress?.call(
          reported.clamp(0, effectiveTotal),
          effectiveTotal,
        );
      },
    );
    onProgress?.call(fileSize, fileSize);

    if (putRes.statusCode == null ||
        putRes.statusCode! < 200 ||
        putRes.statusCode! >= 300) {
      throw CloudApiException(
        'Direct R2 upload failed (HTTP ${putRes.statusCode})',
        statusCode: putRes.statusCode,
      );
    }

    final completeRes = await _dio.post<Map<String, dynamic>>(
      completePath,
      data: {
        'r2Key': r2Key,
        'slug': assignedSlug,
        'filename': filename,
        'mimeType': contentType,
        'size': fileSize,
        'isPublic': isPublic,
        if (mode == CloudAuthMode.apiKey)
          'visibility': isPublic ? 'public' : 'private',
      },
      options: Options(headers: headers),
    );

    if ((completeRes.statusCode != 200 && completeRes.statusCode != 201) ||
        completeRes.data?['file'] is! Map<String, dynamic>) {
      throw CloudApiException(
        _extractError(completeRes.data, completeRes.statusCode),
        statusCode: completeRes.statusCode,
      );
    }

    return CloudFileItem.fromJson(
      completeRes.data!['file'] as Map<String, dynamic>,
    );
  }

  Future<CloudFileItem> updateFile({
    required String baseUrl,
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
    required String idOrSlug,
    bool? isPublic,
    String? filename,
    String? slug,
  }) async {
    final headers = _authHeaders(
      mode: mode,
      sessionCookie: sessionCookie,
      apiKey: apiKey,
    );
    final path = mode == CloudAuthMode.apiKey
        ? '$baseUrl/api/v1/files/$idOrSlug'
        : '$baseUrl/api/files/$idOrSlug';

    final res = await _dio.patch<Map<String, dynamic>>(
      path,
      data: {
        'isPublic': ?isPublic,
        'filename': ?filename,
        'slug': ?slug,
      },
      options: Options(headers: headers),
    );

    if (res.statusCode != 200 || res.data?['file'] is! Map<String, dynamic>) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }

    return CloudFileItem.fromJson(res.data!['file'] as Map<String, dynamic>);
  }

  Future<void> deleteFile({
    required String baseUrl,
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
    required String idOrSlug,
  }) async {
    final headers = _authHeaders(
      mode: mode,
      sessionCookie: sessionCookie,
      apiKey: apiKey,
    );
    final path = mode == CloudAuthMode.apiKey
        ? '$baseUrl/api/v1/files/$idOrSlug'
        : '$baseUrl/api/files/$idOrSlug';

    final res = await _dio.delete<Map<String, dynamic>>(
      path,
      options: Options(headers: headers),
    );
    if (res.statusCode != 200) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }
  }

  Future<void> downloadFile({
    required String url,
    required String savePath,
    required CloudAuthMode mode,
    String? sessionCookie,
    String? apiKey,
    void Function(int received, int total)? onProgress,
  }) async {
    final headers = _authHeaders(
      mode: mode,
      sessionCookie: sessionCookie,
      apiKey: apiKey,
    );

    final res = await _dio.download(
      url,
      savePath,
      options: Options(headers: headers, followRedirects: true),
      onReceiveProgress: onProgress,
    );
    if (res.statusCode != 200 && res.statusCode != 206) {
      throw CloudApiException(
        'Download failed (HTTP ${res.statusCode})',
        statusCode: res.statusCode,
      );
    }
  }

  Future<List<CloudApiKeyItem>> listApiKeys({
    required String baseUrl,
    required String sessionCookie,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '$baseUrl/api/keys',
      options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
    );
    if (res.statusCode != 200 || res.data == null) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }
    final raw = (res.data!['keys'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CloudApiKeyItem.fromJson)
        .toList();
    return raw;
  }

  Future<({String rawKey, CloudApiKeyItem key})> createApiKey({
    required String baseUrl,
    required String sessionCookie,
    required String name,
    int? expiresInDays,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '$baseUrl/api/keys',
      data: {
        'name': name,
        'expiresInDays': ?expiresInDays,
      },
      options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
    );
    if (res.statusCode != 201 || res.data == null) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }
    return (
      rawKey: res.data!['apiKey'] as String,
      key: CloudApiKeyItem.fromJson(res.data!['key'] as Map<String, dynamic>),
    );
  }

  Future<void> revokeApiKey({
    required String baseUrl,
    required String sessionCookie,
    required String id,
  }) async {
    final res = await _dio.delete<Map<String, dynamic>>(
      '$baseUrl/api/keys/$id',
      options: Options(headers: {'Cookie': 'rexon_session=$sessionCookie'}),
    );
    if (res.statusCode != 200) {
      throw CloudApiException(
        _extractError(res.data, res.statusCode),
        statusCode: res.statusCode,
      );
    }
  }

  void dispose() => _dio.close();
}
