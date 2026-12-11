import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_icon_helper.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class FileGridTile extends StatelessWidget {
  final FileNode item;
  final bool isRemote;
  final VoidCallback onTap;
  final VoidCallback onTransfer;
  final VoidCallback? onUploadToCloud;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final VoidCallback onCopy;
  final VoidCallback onMove;

  const FileGridTile({
    super.key,
    required this.item,
    required this.isRemote,
    required this.onTap,
    required this.onTransfer,
    this.onUploadToCloud,
    required this.onDelete,
    required this.onRename,
    required this.onCopy,
    required this.onMove,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final iconData = FileIconHelper.getIcon(item.name, item.isDir);
    final iconColor = FileIconHelper.getColor(item.name, item.isDir);

    return RepaintBoundary(
      child: OneUiCard(
        radius: 22,
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(iconData, color: iconColor, size: 26),
                ),
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded,
                      color: rx.textSecondary, size: 19),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  color: rx.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(color: rx.border),
                  ),
                  onSelected: (val) {
                    switch (val) {
                      case 'transfer':
                        onTransfer();
                        break;
                      case 'cloud_upload':
                        onUploadToCloud?.call();
                        break;
                      case 'copy':
                        onCopy();
                        break;
                      case 'move':
                        onMove();
                        break;
                      case 'rename':
                        onRename();
                        break;
                      case 'delete':
                        onDelete();
                        break;
                    }
                  },
                  itemBuilder: (_) => FileIconHelper.buildFileMenuItems(
                    context: context,
                    isDir: item.isDir,
                    isRemote: isRemote,
                    hasUploadToCloud: onUploadToCloud != null,
                    iconSize: 18,
                    fontSize: 13.5,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              item.name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                color: rx.textPrimary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  item.isDir
                      ? 'Folder'
                      : Formatters.formatBytes(item.size.toInt()),
                  style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
                ),
                Text(
                  Formatters.formatDate(item.modifiedTimestamp)
                      .split(',')
                      .first,
                  style: TextStyle(fontSize: 10.5, color: rx.textMuted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
