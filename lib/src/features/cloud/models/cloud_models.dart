enum CloudAuthMode { none, session, apiKey }

class CloudUser {
  final String id;
  final String email;
  final String name;
  final String role;

  const CloudUser({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
  });

  factory CloudUser.fromJson(Map<String, dynamic> json) {
    return CloudUser(
      id: (json['id'] as String?) ?? '',
      email: (json['email'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'USER',
    );
  }
}

class CloudFileItem {
  final String id;
  final String slug;
  final String filename;
  final String mimeType;
  final int size;
  final bool isPublic;
  final int downloads;
  final String createdAt;
  final String updatedAt;
  final String? url;
  final String? downloadUrl;

  const CloudFileItem({
    required this.id,
    required this.slug,
    required this.filename,
    required this.mimeType,
    required this.size,
    required this.isPublic,
    required this.downloads,
    required this.createdAt,
    required this.updatedAt,
    this.url,
    this.downloadUrl,
  });

  String resolvedUrl(String baseUrl) =>
      (url != null && url!.isNotEmpty) ? url! : '$baseUrl/$slug';

  String resolvedDownloadUrl(String baseUrl) =>
      (downloadUrl != null && downloadUrl!.isNotEmpty)
          ? downloadUrl!
          : '$baseUrl/$slug?download=1';

  factory CloudFileItem.fromJson(Map<String, dynamic> json) {
    return CloudFileItem(
      id: (json['id'] as String?) ?? '',
      slug: (json['slug'] as String?) ?? '',
      filename: (json['filename'] as String?) ?? '',
      mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
      size: (json['size'] as num?)?.toInt() ?? 0,
      isPublic: json['isPublic'] == true,
      downloads: (json['downloads'] as num?)?.toInt() ?? 0,
      createdAt: (json['createdAt'] as String?) ?? '',
      updatedAt: (json['updatedAt'] as String?) ?? '',
      url: json['url'] as String?,
      downloadUrl: json['downloadUrl'] as String?,
    );
  }
}

class CloudStorageSummary {
  final int userFiles;
  final int userBytes;
  final int userPublic;
  final int userPrivate;
  final int userDownloads;
  final int bucketFiles;
  final int bucketBytes;
  final int quotaBytes;
  final String bucketName;
  final String serveMode;

  const CloudStorageSummary({
    required this.userFiles,
    required this.userBytes,
    required this.userPublic,
    required this.userPrivate,
    required this.userDownloads,
    required this.bucketFiles,
    required this.bucketBytes,
    required this.quotaBytes,
    required this.bucketName,
    required this.serveMode,
  });

  factory CloudStorageSummary.fromJson(Map<String, dynamic> json) {
    return CloudStorageSummary(
      userFiles: (json['userFiles'] as num?)?.toInt() ?? 0,
      userBytes: (json['userBytes'] as num?)?.toInt() ?? 0,
      userPublic: (json['userPublic'] as num?)?.toInt() ?? 0,
      userPrivate: (json['userPrivate'] as num?)?.toInt() ?? 0,
      userDownloads: (json['userDownloads'] as num?)?.toInt() ?? 0,
      bucketFiles: (json['bucketFiles'] as num?)?.toInt() ?? 0,
      bucketBytes: (json['bucketBytes'] as num?)?.toInt() ?? 0,
      quotaBytes: (json['quotaBytes'] as num?)?.toInt() ?? 0,
      bucketName: (json['bucketName'] as String?) ?? 'r2',
      serveMode: (json['serveMode'] as String?) ?? 'proxy',
    );
  }
}

class CloudApiKeyItem {
  final String id;
  final String name;
  final String keyPrefix;
  final String? lastUsedAt;
  final String? expiresAt;
  final String createdAt;

  const CloudApiKeyItem({
    required this.id,
    required this.name,
    required this.keyPrefix,
    this.lastUsedAt,
    this.expiresAt,
    required this.createdAt,
  });

  factory CloudApiKeyItem.fromJson(Map<String, dynamic> json) {
    return CloudApiKeyItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      keyPrefix: (json['keyPrefix'] as String?) ?? '',
      lastUsedAt: json['lastUsedAt'] as String?,
      expiresAt: json['expiresAt'] as String?,
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }
}

class CloudUploadTask {
  final String id;
  final String filename;
  final int size;
  final int sentBytes;
  final double? progress;
  final bool isComplete;
  final String? error;

  const CloudUploadTask({
    required this.id,
    required this.filename,
    required this.size,
    this.sentBytes = 0,
    this.progress,
    this.isComplete = false,
    this.error,
  });

  CloudUploadTask copyWith({
    int? sentBytes,
    double? progress,
    bool indeterminate = false,
    bool? isComplete,
    String? error,
  }) {
    return CloudUploadTask(
      id: id,
      filename: filename,
      size: size,
      sentBytes: sentBytes ?? this.sentBytes,
      progress: indeterminate ? null : (progress ?? this.progress),
      isComplete: isComplete ?? this.isComplete,
      error: error,
    );
  }
}

