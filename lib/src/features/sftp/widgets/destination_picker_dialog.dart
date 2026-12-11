import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/sftp/widgets/create_folder_dialog.dart';
import 'package:rexon_home/src/features/sftp/widgets/path_breadcrumbs.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

Future<String?> showDestinationFolderPicker(
  BuildContext context, {
  required bool isRemote,
  required String initialPath,
  required String title,
}) async {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _DestinationPickerSheet(
      isRemote: isRemote,
      initialPath: initialPath,
      title: title,
    ),
  );
}

class _DestinationPickerSheet extends StatefulWidget {
  final bool isRemote;
  final String initialPath;
  final String title;

  const _DestinationPickerSheet({
    required this.isRemote,
    required this.initialPath,
    required this.title,
  });

  @override
  State<_DestinationPickerSheet> createState() =>
      _DestinationPickerSheetState();
}

class _DestinationPickerSheetState extends State<_DestinationPickerSheet> {
  late String _currentPath;
  List<FileNode> _folders = [];
  bool _isLoading = true;
  bool _showHiddenFolders = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currentPath = widget.initialPath.isEmpty ? '/' : widget.initialPath;
    _loadFolders(_currentPath);
  }

  Future<void> _loadFolders(String path) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final allNodes = widget.isRemote
          ? await listRemoteDir(path: path, sortBy: SortBy.name)
          : await listLocalDir(path: path, sortBy: SortBy.name);

      final dirsOnly = allNodes.where((n) {
        if (!n.isDir) return false;
        if (!_showHiddenFolders && n.name.startsWith('.')) return false;
        return true;
      }).toList();

      if (mounted) {
        setState(() {
          _currentPath = path;
          _folders = dirsOnly;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _createNewFolder() async {
    final folderName = await showCreateFolderDialog(context);
    if (folderName != null && folderName.trim().isNotEmpty) {
      final target = _currentPath.endsWith('/')
          ? '$_currentPath${folderName.trim()}'
          : '$_currentPath/${folderName.trim()}';
      try {
        if (widget.isRemote) {
          await createRemoteDir(path: target);
        } else {
          await createLocalDir(path: target);
        }
        await _loadFolders(_currentPath);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to create folder: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Container(
      height: MediaQuery.of(context).size.height * 0.80,
      decoration: BoxDecoration(
        color: rx.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: rx.border)),
      ),
      child: Column(
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: rx.textMuted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: rx.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    widget.isRemote
                        ? Icons.cloud_outlined
                        : Icons.folder_open_rounded,
                    color: rx.accent,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        style: AppTheme.headerStyle(
                          fontSize: 16.5,
                          color: rx.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.isRemote
                            ? 'Remote server directory'
                            : 'Local device directory',
                        style: TextStyle(fontSize: 12, color: rx.textSecondary),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip:
                      _showHiddenFolders ? 'Hide dot folders' : 'Show dot folders',
                  icon: Icon(
                    _showHiddenFolders
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    color: rx.textSecondary,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() => _showHiddenFolders = !_showHiddenFolders);
                    _loadFolders(_currentPath);
                  },
                ),
                IconButton(
                  tooltip: 'New subfolder',
                  icon: Icon(Icons.create_new_folder_outlined, color: rx.accent),
                  onPressed: _createNewFolder,
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: rx.textSecondary),
                  onPressed: () => Navigator.of(context).pop(null),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: rx.border),
          PathBreadcrumbs(
            path: _currentPath,
            onPathSelected: (newPath) => _loadFolders(newPath),
          ),
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: rx.accent))
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Error loading folder: $_error',
                            style: TextStyle(color: rx.danger),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : _folders.isEmpty
                        ? Center(
                            child: Text(
                              'No subfolders in this directory',
                              style: TextStyle(color: rx.textMuted),
                            ),
                          )
                        : ListView.builder(
                            physics: const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics()),
                            itemExtent: 66.0,
                            scrollCacheExtent:
                                const ScrollCacheExtent.pixels(500.0),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            itemCount: _folders.length,
                            itemBuilder: (context, index) {
                              final folder = _folders[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: OneUiCard(
                                  radius: 18,
                                  color: rx.card,
                                  child: ListTile(
                                    onTap: () => _loadFolders(folder.path),
                                    leading: Icon(
                                      Icons.folder_rounded,
                                      color: rx.warning,
                                      size: 24,
                                    ),
                                    title: Text(
                                      folder.name,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                        color: rx.textPrimary,
                                      ),
                                    ),
                                    trailing: Icon(
                                      Icons.chevron_right_rounded,
                                      color: rx.textMuted,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
          ),
          SafeArea(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: rx.surface,
                border: Border(top: BorderSide(color: rx.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop(_currentPath),
                  icon: const Icon(Icons.check_circle_rounded),
                  label: Text(
                    'Select "${_currentPath == '/' ? '/' : _currentPath.split('/').last}"',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
