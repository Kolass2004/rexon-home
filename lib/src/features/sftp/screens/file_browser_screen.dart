import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/features/sftp/screens/transfer_manager_screen.dart';
import 'package:rexon_home/src/features/sftp/widgets/create_folder_dialog.dart';
import 'package:rexon_home/src/features/sftp/widgets/destination_picker_dialog.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_grid_tile.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_tile.dart';
import 'package:rexon_home/src/features/sftp/widgets/path_breadcrumbs.dart';
import 'package:rexon_home/src/features/sftp/widgets/transfer_bar.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class FileBrowserScreen extends ConsumerStatefulWidget {
  final VoidCallback onDisconnect;
  final ValueChanged<FileNode>? onUploadLocalToCloud;

  const FileBrowserScreen({
    super.key,
    required this.onDisconnect,
    this.onUploadLocalToCloud,
  });

  @override
  ConsumerState<FileBrowserScreen> createState() => _FileBrowserScreenState();
}

class _FileBrowserScreenState extends ConsumerState<FileBrowserScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isGridView = false;
  bool _showHiddenFiles = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _showTransferSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const TransferManagerSheet(),
    );
  }

  Future<void> _createNewFolderInCurrentTab() async {
    final folderName = await showCreateFolderDialog(context);
    if (folderName != null && folderName.trim().isNotEmpty) {
      if (_tabController.index == 0) {
        await ref.read(sftpProvider.notifier).createFolder(folderName);
      } else {
        await ref.read(localStorageProvider.notifier).createFolder(folderName);
      }
    }
  }

  bool _canNavigateUp(SftpState sftpState, LocalStorageState localState) {
    if (_tabController.index == 0) {
      return sftpState.currentPath != '/' && sftpState.currentPath.isNotEmpty;
    }
    if (localState.currentPath.isNotEmpty) {
      final parent = Directory(localState.currentPath).parent.path;
      return parent != localState.currentPath &&
          parent.isNotEmpty &&
          parent != '/';
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final sftpState = ref.watch(sftpProvider);
    final localState = ref.watch(localStorageProvider);
    final rx = context.rx;
    final canUp = _canNavigateUp(sftpState, localState);

    return PopScope(
      canPop: !canUp,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (_tabController.index == 0) {
          await ref.read(sftpProvider.notifier).navigateUp();
        } else {
          await ref.read(localStorageProvider.notifier).navigateUp();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 18,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                sftpState.activeHost != null
                    ? '${sftpState.activeUser}@${sftpState.activeHost}'
                    : 'My Files',
                style: AppTheme.headerStyle(fontSize: 18, color: rx.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: rx.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Connected (SSH/SFTP)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: rx.success,
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            if (canUp)
              IconButton(
                icon: Icon(Icons.arrow_upward_rounded, color: rx.textSecondary),
                tooltip: 'Parent folder',
                onPressed: () {
                  if (_tabController.index == 0) {
                    ref.read(sftpProvider.notifier).navigateUp();
                  } else {
                    ref.read(localStorageProvider.notifier).navigateUp();
                  }
                },
              ),
            IconButton(
              icon: Icon(Icons.create_new_folder_outlined, color: rx.accent),
              tooltip: 'New folder',
              onPressed: _createNewFolderInCurrentTab,
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: rx.textPrimary),
              tooltip: 'Options',
              color: rx.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: rx.border),
              ),
              onSelected: (val) async {
                switch (val) {
                  case 'toggle_view':
                    setState(() => _isGridView = !_isGridView);
                    break;
                  case 'toggle_hidden':
                    setState(() => _showHiddenFiles = !_showHiddenFiles);
                    break;
                  case 'sort_name':
                    if (_tabController.index == 0) {
                      ref.read(sftpProvider.notifier).setSortBy(SortBy.name);
                    } else {
                      ref
                          .read(localStorageProvider.notifier)
                          .setSortBy(SortBy.name);
                    }
                    break;
                  case 'sort_date':
                    if (_tabController.index == 0) {
                      ref.read(sftpProvider.notifier).setSortBy(SortBy.date);
                    } else {
                      ref
                          .read(localStorageProvider.notifier)
                          .setSortBy(SortBy.date);
                    }
                    break;
                  case 'sort_size':
                    if (_tabController.index == 0) {
                      ref.read(sftpProvider.notifier).setSortBy(SortBy.size);
                    } else {
                      ref
                          .read(localStorageProvider.notifier)
                          .setSortBy(SortBy.size);
                    }
                    break;
                  case 'refresh':
                    if (_tabController.index == 0) {
                      ref
                          .read(sftpProvider.notifier)
                          .loadDirectory(sftpState.currentPath);
                    } else {
                      ref
                          .read(localStorageProvider.notifier)
                          .loadDirectory(localState.currentPath);
                    }
                    break;
                  case 'disconnect':
                    await ref.read(sftpProvider.notifier).disconnect();
                    widget.onDisconnect();
                    break;
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'toggle_view',
                  child: Row(
                    children: [
                      Icon(
                        _isGridView
                            ? Icons.view_list_rounded
                            : Icons.grid_view_rounded,
                        color: rx.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _isGridView ? 'List view' : 'Grid view',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'toggle_hidden',
                  child: Row(
                    children: [
                      Icon(
                        _showHiddenFiles
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: rx.info,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        _showHiddenFiles
                            ? 'Hide hidden files'
                            : 'Show hidden files',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ],
                  ),
                ),
                const PopupMenuDivider(height: 1),
                PopupMenuItem(
                  enabled: false,
                  height: 28,
                  child: Text(
                    'Sort by',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: rx.textMuted,
                    ),
                  ),
                ),
                PopupMenuItem(
                  value: 'sort_name',
                  child: Row(
                    children: [
                      Icon(Icons.sort_by_alpha_rounded,
                          color: rx.textSecondary, size: 18),
                      const SizedBox(width: 12),
                      const Text('Name', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'sort_date',
                  child: Row(
                    children: [
                      Icon(Icons.calendar_today_rounded,
                          color: rx.textSecondary, size: 18),
                      const SizedBox(width: 12),
                      const Text('Date modified',
                          style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'sort_size',
                  child: Row(
                    children: [
                      Icon(Icons.data_usage_rounded,
                          color: rx.textSecondary, size: 18),
                      const SizedBox(width: 12),
                      const Text('Size', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                const PopupMenuDivider(height: 1),
                PopupMenuItem(
                  value: 'refresh',
                  child: Row(
                    children: [
                      Icon(Icons.sync_rounded, color: rx.accent, size: 20),
                      const SizedBox(width: 12),
                      const Text('Refresh folder',
                          style: TextStyle(fontSize: 14)),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'disconnect',
                  child: Row(
                    children: [
                      Icon(Icons.power_settings_new_rounded,
                          color: rx.danger, size: 20),
                      const SizedBox(width: 12),
                      Text('Disconnect',
                          style: TextStyle(color: rx.danger, fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
          bottom: TabBar(
            controller: _tabController,
            indicatorColor: rx.accent,
            indicatorWeight: 3,
            indicatorSize: TabBarIndicatorSize.label,
            labelColor: rx.accent,
            unselectedLabelColor: rx.textMuted,
            labelStyle:
                const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            tabs: const [
              Tab(
                icon: Icon(Icons.dns_rounded, size: 20),
                text: 'Remote Server',
              ),
              Tab(
                icon: Icon(Icons.phone_android_rounded, size: 20),
                text: 'Local Storage',
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (v) =>
                    setState(() => _searchQuery = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Filter files in current folder...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildFilePane(
                    path: sftpState.currentPath,
                    files: sftpState.files,
                    isRemote: true,
                    errorMessage: sftpState.errorMessage,
                    onPathSelected: (p) =>
                        ref.read(sftpProvider.notifier).navigateTo(p),
                    onItemTap: (item) {
                      if (item.isDir) {
                        ref.read(sftpProvider.notifier).navigateTo(item.path);
                      }
                    },
                    onTransfer: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: false,
                        initialPath: localState.currentPath,
                        title: 'Download "${item.name}" to Local',
                      );
                      if (dest == null) return;
                      ref.read(transferProvider.notifier).startDownload(
                            remotePath: item.path,
                            localPath: dest,
                            fileName: item.name,
                          );
                      messenger.showSnackBar(
                        SnackBar(
                          content:
                              Text('Downloading "${item.name}" to $dest...'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    onCopy: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: true,
                        initialPath: sftpState.currentPath,
                        title: 'Copy "${item.name}" to Remote Folder',
                      );
                      if (dest == null) return;
                      final ok = await ref
                          .read(sftpProvider.notifier)
                          .copyItem(item, dest);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Copied "${item.name}" to $dest')),
                        );
                      }
                    },
                    onMove: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: true,
                        initialPath: sftpState.currentPath,
                        title: 'Move "${item.name}" to Remote Folder',
                      );
                      if (dest == null) return;
                      final ok = await ref
                          .read(sftpProvider.notifier)
                          .moveItem(item, dest);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Moved "${item.name}" to $dest')),
                        );
                      }
                    },
                    onDelete: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final ok = await ref
                          .read(sftpProvider.notifier)
                          .deleteItem(item);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(content: Text('Deleted "${item.name}"')),
                        );
                      }
                    },
                    onRename: (item) async {
                      final newName =
                          await showRenameDialog(context, item.name);
                      if (newName != null) {
                        await ref
                            .read(sftpProvider.notifier)
                            .renameItem(item, newName);
                      }
                    },
                  ),
                  _buildFilePane(
                    path: localState.currentPath,
                    files: localState.files,
                    isRemote: false,
                    errorMessage: localState.errorMessage,
                    onPathSelected: (p) =>
                        ref.read(localStorageProvider.notifier).navigateTo(p),
                    onItemTap: (item) {
                      if (item.isDir) {
                        ref
                            .read(localStorageProvider.notifier)
                            .navigateTo(item.path);
                      }
                    },
                    onTransfer: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: true,
                        initialPath: sftpState.currentPath,
                        title: 'Upload "${item.name}" to Remote Server',
                      );
                      if (dest == null) return;
                      ref.read(transferProvider.notifier).startUpload(
                            localPath: item.path,
                            remotePath: dest,
                            fileName: item.name,
                          );
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text('Uploading "${item.name}" to $dest...'),
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
                    onUploadToCloud: widget.onUploadLocalToCloud,
                    onCopy: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: false,
                        initialPath: localState.currentPath,
                        title: 'Copy "${item.name}" to Local Folder',
                      );
                      if (dest == null) return;
                      final ok = await ref
                          .read(localStorageProvider.notifier)
                          .copyItem(item, dest);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Copied "${item.name}" to $dest')),
                        );
                      }
                    },
                    onMove: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final dest = await showDestinationFolderPicker(
                        context,
                        isRemote: false,
                        initialPath: localState.currentPath,
                        title: 'Move "${item.name}" to Local Folder',
                      );
                      if (dest == null) return;
                      final ok = await ref
                          .read(localStorageProvider.notifier)
                          .moveItem(item, dest);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(
                              content: Text('Moved "${item.name}" to $dest')),
                        );
                      }
                    },
                    onDelete: (item) async {
                      final messenger = ScaffoldMessenger.of(context);
                      final ok = await ref
                          .read(localStorageProvider.notifier)
                          .deleteItem(item);
                      if (ok) {
                        messenger.showSnackBar(
                          SnackBar(content: Text('Deleted "${item.name}"')),
                        );
                      }
                    },
                    onRename: (item) async {
                      final newName =
                          await showRenameDialog(context, item.name);
                      if (newName != null) {
                        await ref
                            .read(localStorageProvider.notifier)
                            .renameItem(item, newName);
                      }
                    },
                  ),
                ],
              ),
            ),
            TransferBar(onTap: _showTransferSheet),
          ],
        ),
      ),
    );
  }

  Widget _buildFilePane({
    required String path,
    required List<FileNode> files,
    required bool isRemote,
    required String? errorMessage,
    required ValueChanged<String> onPathSelected,
    required ValueChanged<FileNode> onItemTap,
    required ValueChanged<FileNode> onTransfer,
    ValueChanged<FileNode>? onUploadToCloud,
    required ValueChanged<FileNode> onCopy,
    required ValueChanged<FileNode> onMove,
    required ValueChanged<FileNode> onDelete,
    required ValueChanged<FileNode> onRename,
  }) {
    final rx = context.rx;
    final filtered = files.where((f) {
      if (!_showHiddenFiles && f.name.startsWith('.')) return false;
      if (_searchQuery.isNotEmpty &&
          !f.name.toLowerCase().contains(_searchQuery)) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        PathBreadcrumbs(path: path, onPathSelected: onPathSelected),
        if (errorMessage != null && errorMessage.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: rx.danger.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              'Error: $errorMessage',
              style: TextStyle(color: rx.danger, fontSize: 13),
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.folder_open_rounded,
                        size: 54,
                        color: rx.textMuted.withValues(alpha: 0.45),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _searchQuery.isNotEmpty
                            ? 'No matching files found'
                            : 'Folder is empty',
                        style: TextStyle(color: rx.textMuted, fontSize: 15),
                      ),
                    ],
                  ),
                )
              : _isGridView
                  ? GridView.builder(
                      physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics()),
                      scrollCacheExtent: const ScrollCacheExtent.pixels(600.0),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        childAspectRatio: 0.95,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return FileGridTile(
                          item: item,
                          isRemote: isRemote,
                          onTap: () => onItemTap(item),
                          onTransfer: () => onTransfer(item),
                          onUploadToCloud: onUploadToCloud != null
                              ? () => onUploadToCloud(item)
                              : null,
                          onCopy: () => onCopy(item),
                          onMove: () => onMove(item),
                          onDelete: () => onDelete(item),
                          onRename: () => onRename(item),
                        );
                      },
                    )
                  : ListView.builder(
                      physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics()),
                      itemExtent: 78.0,
                      scrollCacheExtent: const ScrollCacheExtent.pixels(600.0),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return FileTile(
                          item: item,
                          isRemote: isRemote,
                          onTap: () => onItemTap(item),
                          onTransfer: () => onTransfer(item),
                          onUploadToCloud: onUploadToCloud != null
                              ? () => onUploadToCloud(item)
                              : null,
                          onCopy: () => onCopy(item),
                          onMove: () => onMove(item),
                          onDelete: () => onDelete(item),
                          onRename: () => onRename(item),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
