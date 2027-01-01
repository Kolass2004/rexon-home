import 'package:flutter/foundation.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';

const String kDriveFolderMime = 'application/vnd.google-apps.folder';
const String kGoogleDocMime = 'application/vnd.google-apps.document';
const String kGoogleSheetMime = 'application/vnd.google-apps.spreadsheet';
const String kGoogleSlideMime = 'application/vnd.google-apps.presentation';
const String kGoogleDrawingMime = 'application/vnd.google-apps.drawing';

enum DriveFilterMode {
  myDrive,
  allFiles,
  starred,
  sharedWithMe,
  recent,
  trash,
}

enum DriveSortMode {
  foldersFirst,
  modifiedNewest,
  nameAz,
  largestFirst,
}

@immutable
class DriveExportSpec {
  final String exportMimeType;
  final String extension;
  final String label;

  const DriveExportSpec({
    required this.exportMimeType,
    required this.extension,
    required this.label,
  });
}

@immutable
class DriveBreadcrumb {
  final String id;
  final String name;

  const DriveBreadcrumb({required this.id, required this.name});

  static const root = DriveBreadcrumb(id: 'root', name: 'My Drive');
}

@immutable
class DriveQuotaInfo {
  final int? limitBytes;
  final int usageBytes;
  final int usageInDriveBytes;
  final int usageInTrashBytes;
  final String? userDisplayName;
  final String? userEmail;
  final String? userPhotoLink;

  const DriveQuotaInfo({
    this.limitBytes,
    this.usageBytes = 0,
    this.usageInDriveBytes = 0,
    this.usageInTrashBytes = 0,
    this.userDisplayName,
    this.userEmail,
    this.userPhotoLink,
  });

  double get usedRatio {
    final limit = limitBytes;
    if (limit == null || limit <= 0) return 0.0;
    return (usageBytes / limit).clamp(0.0, 1.0);
  }

  factory DriveQuotaInfo.fromAboutJson(Map<String, dynamic> json) {
    final quota = json['storageQuota'] as Map<String, dynamic>? ?? const {};
    final user = json['user'] as Map<String, dynamic>? ?? const {};
    return DriveQuotaInfo(
      limitBytes: int.tryParse('${quota['limit'] ?? ''}'),
      usageBytes: int.tryParse('${quota['usage'] ?? '0'}') ?? 0,
      usageInDriveBytes: int.tryParse('${quota['usageInDrive'] ?? '0'}') ?? 0,
      usageInTrashBytes:
          int.tryParse('${quota['usageInDriveTrash'] ?? '0'}') ?? 0,
      userDisplayName: user['displayName'] as String?,
      userEmail: user['emailAddress'] as String?,
      userPhotoLink: user['photoLink'] as String?,
    );
  }
}

@immutable
class DriveFileItem {
  final String id;
  final String name;
  final String mimeType;
  final int? sizeBytes;
  final DateTime? modifiedTime;
  final DateTime? createdTime;
  final List<String> parents;
  final bool starred;
  final bool trashed;
  final bool shared;
  final String? webViewLink;
  final String? webContentLink;
  final String? thumbnailLink;
  final String? ownerName;

  const DriveFileItem({
    required this.id,
    required this.name,
    required this.mimeType,
    this.sizeBytes,
    this.modifiedTime,
    this.createdTime,
    this.parents = const [],
    this.starred = false,
    this.trashed = false,
    this.shared = false,
    this.webViewLink,
    this.webContentLink,
    this.thumbnailLink,
    this.ownerName,
  });

  bool get isFolder => mimeType == kDriveFolderMime;

  bool get isGoogleWorkspaceDoc =>
      mimeType.startsWith('application/vnd.google-apps.') && !isFolder;

  String get directShareUrl =>
      webViewLink ?? 'https://drive.google.com/file/d/$id/view';

  String get typeLabel {
    if (isFolder) return 'Folder';
    return switch (mimeType) {
      kGoogleDocMime => 'Google Doc',
      kGoogleSheetMime => 'Google Sheet',
      kGoogleSlideMime => 'Google Slides',
      kGoogleDrawingMime => 'Google Drawing',
      'application/pdf' => 'PDF',
      _ when mimeType.startsWith('image/') => 'Image',
      _ when mimeType.startsWith('video/') => 'Video',
      _ when mimeType.startsWith('audio/') => 'Audio',
      _ when mimeType.startsWith('text/') => 'Text',
      _ when mimeType.contains('zip') || mimeType.contains('archive') =>
        'Archive',
      _ => 'File',
    };
  }

  /// Export target when downloading native Google Workspace documents.
  DriveExportSpec? get defaultExportSpec => switch (mimeType) {
        kGoogleDocMime => const DriveExportSpec(
            exportMimeType:
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            extension: '.docx',
            label: 'Word (.docx)',
          ),
        kGoogleSheetMime => const DriveExportSpec(
            exportMimeType:
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            extension: '.xlsx',
            label: 'Excel (.xlsx)',
          ),
        kGoogleSlideMime => const DriveExportSpec(
            exportMimeType:
                'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            extension: '.pptx',
            label: 'PowerPoint (.pptx)',
          ),
        kGoogleDrawingMime => const DriveExportSpec(
            exportMimeType: 'image/png',
            extension: '.png',
            label: 'PNG Image (.png)',
          ),
        _ when isGoogleWorkspaceDoc => const DriveExportSpec(
            exportMimeType: 'application/pdf',
            extension: '.pdf',
            label: 'PDF (.pdf)',
          ),
        _ => null,
      };

  /// Filename safe for saving onto local filesystem (appending extension if exported).
  String localDownloadFilename([DriveExportSpec? exportSpec]) {
    final base = Formatters.sanitizePathSegment(
      name,
      fallback: 'drive_file_$id',
    );
    final spec = exportSpec ?? defaultExportSpec;
    if (spec == null) return base;
    if (base.toLowerCase().endsWith(spec.extension.toLowerCase())) return base;
    return '$base${spec.extension}';
  }

  DriveFileItem copyWith({
    String? name,
    bool? starred,
    bool? trashed,
    bool? shared,
    String? webViewLink,
    DateTime? modifiedTime,
  }) {
    return DriveFileItem(
      id: id,
      name: name ?? this.name,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      modifiedTime: modifiedTime ?? this.modifiedTime,
      createdTime: createdTime,
      parents: parents,
      starred: starred ?? this.starred,
      trashed: trashed ?? this.trashed,
      shared: shared ?? this.shared,
      webViewLink: webViewLink ?? this.webViewLink,
      webContentLink: webContentLink,
      thumbnailLink: thumbnailLink,
      ownerName: ownerName,
    );
  }

  factory DriveFileItem.fromJson(Map<String, dynamic> json) {
    final parentsRaw = json['parents'] as List<dynamic>? ?? const [];
    final ownersRaw = json['owners'] as List<dynamic>? ?? const [];
    String? owner;
    if (ownersRaw.isNotEmpty && ownersRaw.first is Map<String, dynamic>) {
      final first = ownersRaw.first as Map<String, dynamic>;
      owner = (first['displayName'] ?? first['emailAddress']) as String?;
    }
    return DriveFileItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled',
      mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
      sizeBytes: int.tryParse('${json['size'] ?? ''}'),
      modifiedTime: DateTime.tryParse(json['modifiedTime'] as String? ?? ''),
      createdTime: DateTime.tryParse(json['createdTime'] as String? ?? ''),
      parents: parentsRaw.map((e) => e.toString()).toList(),
      starred: json['starred'] == true,
      trashed: json['trashed'] == true,
      shared: json['shared'] == true,
      webViewLink: json['webViewLink'] as String?,
      webContentLink: json['webContentLink'] as String?,
      thumbnailLink: json['thumbnailLink'] as String?,
      ownerName: owner,
    );
  }
}

