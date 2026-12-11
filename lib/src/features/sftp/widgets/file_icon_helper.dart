import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

class FileIconHelper {
  static IconData getIcon(String name, bool isDir) {
    if (isDir) return Icons.folder_rounded;
    final ext = name.split('.').last.toLowerCase();
    switch (ext) {
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'webp':
      case 'svg':
        return Icons.image_rounded;
      case 'mp4':
      case 'mkv':
      case 'mov':
      case 'avi':
        return Icons.movie_rounded;
      case 'mp3':
      case 'flac':
      case 'wav':
      case 'm4a':
      case 'ogg':
        return Icons.music_note_rounded;
      case 'zip':
      case 'tar':
      case 'gz':
      case '7z':
      case 'rar':
        return Icons.folder_zip_rounded;
      case 'pdf':
      case 'doc':
      case 'docx':
      case 'txt':
        return Icons.description_rounded;
      case 'rs':
      case 'dart':
      case 'py':
      case 'js':
      case 'ts':
      case 'html':
      case 'json':
      case 'sh':
        return Icons.code_rounded;
      case 'apk':
        return Icons.android_rounded;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  static Color getColor(String name, bool isDir) {
    if (isDir) return const Color(0xFFF59E0B);
    final ext = name.split('.').last.toLowerCase();
    switch (ext) {
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'webp':
      case 'svg':
        return const Color(0xFF06B6D4);
      case 'mp4':
      case 'mkv':
      case 'mov':
      case 'avi':
      case 'webm':
        return const Color(0xFF8B5CF6);
      case 'mp3':
      case 'flac':
      case 'wav':
      case 'm4a':
      case 'ogg':
        return const Color(0xFFEC4899);
      case 'zip':
      case 'tar':
      case 'gz':
      case '7z':
      case 'rar':
      case 'xz':
        return const Color(0xFFF97316);
      case 'rs':
      case 'dart':
      case 'py':
      case 'js':
      case 'ts':
      case 'html':
      case 'json':
      case 'sh':
      case 'yaml':
      case 'yml':
        return const Color(0xFF10B981);
      case 'pdf':
        return const Color(0xFFEF4444);
      case 'doc':
      case 'docx':
      case 'txt':
      case 'md':
      case 'csv':
        return const Color(0xFF38BDF8);
      case 'apk':
        return const Color(0xFF84CC16);
      case 'img':
      case 'iso':
      case 'bin':
        return const Color(0xFFEAB308);
      default:
        return const Color(0xFF7B8FA6);
    }
  }

  static List<PopupMenuEntry<String>> buildFileMenuItems({
    BuildContext? context,
    required bool isDir,
    required bool isRemote,
    required bool hasUploadToCloud,
    double iconSize = 18,
    double fontSize = 14,
  }) {
    final rx = context?.rx ?? RexonColors.dark;
    return [
      if (!isDir)
        PopupMenuItem(
          value: 'transfer',
          child: Row(
            children: [
              Icon(
                isRemote ? Icons.download_rounded : Icons.upload_rounded,
                color: rx.accent,
                size: iconSize,
              ),
              const SizedBox(width: 10),
              Text(
                isRemote ? 'Download to phone...' : 'Upload to server...',
                style: TextStyle(fontSize: fontSize),
              ),
            ],
          ),
        ),
      if (!isDir && !isRemote && hasUploadToCloud)
        PopupMenuItem(
          value: 'cloud_upload',
          child: Row(
            children: [
              Icon(
                Icons.cloud_upload_rounded,
                color: rx.info,
                size: iconSize,
              ),
              const SizedBox(width: 10),
              Text('Upload to Rexon Cloud',
                  style: TextStyle(fontSize: fontSize)),
            ],
          ),
        ),
      PopupMenuItem(
        value: 'copy',
        child: Row(
          children: [
            Icon(Icons.copy_rounded, color: rx.info, size: iconSize),
            const SizedBox(width: 10),
            Text('Copy to...', style: TextStyle(fontSize: fontSize)),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'move',
        child: Row(
          children: [
            Icon(Icons.drive_file_move_outlined,
                color: rx.warning, size: iconSize),
            const SizedBox(width: 10),
            Text('Move to...', style: TextStyle(fontSize: fontSize)),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'rename',
        child: Row(
          children: [
            Icon(Icons.edit_outlined, color: rx.textSecondary, size: iconSize),
            const SizedBox(width: 10),
            Text('Rename', style: TextStyle(fontSize: fontSize)),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            Icon(Icons.delete_outline_rounded, color: rx.danger, size: iconSize),
            const SizedBox(width: 10),
            Text('Delete',
                style: TextStyle(color: rx.danger, fontSize: fontSize)),
          ],
        ),
      ),
    ];
  }
}
