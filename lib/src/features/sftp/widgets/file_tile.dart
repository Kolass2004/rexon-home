import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_icon_helper.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class FileTile extends StatelessWidget {
  final FileNode item;
  final bool isRemote;
  final VoidCallback onTap;
  final VoidCallback onTransfer;
  final VoidCallback? onUploadToCloud;
  final VoidCallback onDelete;
  final VoidCallback onRename;
  final VoidCallback onCopy;
  final VoidCallback onMove;

  const FileTile({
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
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: OneUiCard(
          radius: 20,
          child: ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
            onTap: onTap,
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(iconData, color: iconColor, size: 22),
            ),
            title: Text(
              item.name,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: rx.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  if (!item.isDir) ...[
                    Text(
                      Formatters.formatBytes(item.size.toInt()),
                      style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
                    ),
                    const SizedBox(width: 6),
                    Text('•',
                        style: TextStyle(fontSize: 11, color: rx.textMuted)),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    Formatters.formatDate(item.modifiedTimestamp),
                    style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                  ),
                ],
              ),
            ),
            trailing: PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded,
                  color: rx.textSecondary, size: 20),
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
                iconSize: 20,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
