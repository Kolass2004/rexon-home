import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_icon_helper.dart';

class CloudFileTile extends StatelessWidget {
  final CloudFileItem item;
  final String baseUrl;
  final VoidCallback onShareLink;
  final VoidCallback onCopyLink;
  final VoidCallback onOpenInBrowser;
  final VoidCallback onDownload;
  final VoidCallback onToggleVisibility;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const CloudFileTile({
    super.key,
    required this.item,
    required this.baseUrl,
    required this.onShareLink,
    required this.onCopyLink,
    required this.onOpenInBrowser,
    required this.onDownload,
    required this.onToggleVisibility,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final icon = FileIconHelper.getIcon(item.filename, false);
    final iconColor = FileIconHelper.getColor(item.filename, false);
    final visColor = item.isPublic ? rx.success : rx.warning;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onOpenInBrowser,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.filename,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: rx.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: visColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          item.isPublic ? 'Public' : 'Private',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: visColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Text(
                        Formatters.formatBytes(item.size),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: rx.textSecondary,
                        ),
                      ),
                      Text(
                        '  •  ',
                        style: TextStyle(fontSize: 11, color: rx.textMuted),
                      ),
                      Expanded(
                        child: Text(
                          '/${item.slug}',
                          style: TextStyle(fontSize: 12, color: rx.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Share link',
              icon: Icon(Icons.share_rounded, size: 19, color: rx.accent),
              onPressed: onShareLink,
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded,
                  size: 19, color: rx.textSecondary),
              color: rx.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: rx.border),
              ),
              onSelected: (val) {
                switch (val) {
                  case 'copy':
                    onCopyLink();
                    break;
                  case 'download':
                    onDownload();
                    break;
                  case 'open':
                    onOpenInBrowser();
                    break;
                  case 'toggle':
                    onToggleVisibility();
                    break;
                  case 'edit':
                    onEdit();
                    break;
                  case 'delete':
                    onDelete();
                    break;
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'copy',
                  child: Row(
                    children: [
                      Icon(Icons.copy_rounded, size: 18, color: rx.info),
                      const SizedBox(width: 10),
                      const Text('Copy link'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'download',
                  child: Row(
                    children: [
                      Icon(Icons.download_rounded, size: 18, color: rx.info),
                      const SizedBox(width: 10),
                      const Text('Download to phone'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'open',
                  child: Row(
                    children: [
                      Icon(Icons.open_in_new_rounded,
                          size: 18, color: rx.accent),
                      const SizedBox(width: 10),
                      const Text('Open link'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: Row(
                    children: [
                      Icon(
                        item.isPublic
                            ? Icons.lock_outline_rounded
                            : Icons.public_rounded,
                        size: 18,
                        color: rx.warning,
                      ),
                      const SizedBox(width: 10),
                      Text(item.isPublic ? 'Make private' : 'Make public'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: Row(
                    children: [
                      Icon(Icons.edit_outlined,
                          size: 18, color: rx.textSecondary),
                      const SizedBox(width: 10),
                      const Text('Rename / Edit slug'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline_rounded,
                          size: 18, color: rx.danger),
                      const SizedBox(width: 10),
                      Text('Delete', style: TextStyle(color: rx.danger)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
