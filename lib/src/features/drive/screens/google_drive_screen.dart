import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/share_upload_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/drive/models/drive_models.dart';
import 'package:rexon_home/src/features/drive/providers/drive_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:url_launcher/url_launcher.dart';

class GoogleDriveScreen extends ConsumerStatefulWidget {
  const GoogleDriveScreen({super.key});

  @override
  ConsumerState<GoogleDriveScreen> createState() => _GoogleDriveScreenState();
}

class _GoogleDriveScreenState extends ConsumerState<GoogleDriveScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(googleAuthProvider);
      final drive = ref.read(driveProvider);
      if (auth.isSignedIn &&
          auth.hasDriveScope &&
          drive.files.isEmpty &&
          !drive.isLoading) {
        unawaited(ref.read(driveProvider.notifier).refresh());
      }
    });
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.pixels >= pos.maxScrollExtent - 280) {
      unawaited(ref.read(driveProvider.notifier).loadMore());
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadFiles() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty) return;

    final files = <File>[];
    final names = <String>[];
    for (final pf in picked) {
      final path = pf.path;
      if (path != null && path.isNotEmpty) {
        files.add(File(path));
        names.add(pf.name);
      }
    }
    if (files.isEmpty) return;

    try {
      final uploaded = await ref
          .read(driveProvider.notifier)
          .uploadFiles(files, customNames: names);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            uploaded.length == 1
                ? 'Uploaded "${uploaded.first.name}" to Google Drive'
                : 'Uploaded ${uploaded.length} files to Google Drive',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Upload failed: $e')),
      );
    }
  }

  Future<void> _showCreateFolderDialog() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Drive Folder'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: 'Folder name',
          ),
          onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    final created = await ref.read(driveProvider.notifier).createFolder(name);
    if (!mounted) return;
    if (created != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Created folder "${created.name}"')),
      );
    }
  }

  Future<void> _showRenameDialog(DriveFileItem item) async {
    final ctrl = TextEditingController(text: item.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'New name'),
          onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || !mounted) return;
    final ok =
        await ref.read(driveProvider.notifier).renameItem(item, newName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Renamed to "$newName"' : 'Rename failed')),
    );
  }

  Future<void> _downloadItem(DriveFileItem item) async {
    try {
      final path =
          await ref.read(driveProvider.notifier).downloadToLocal(item);
      if (!mounted || path == null) return;
      final savedName = path.split('/').last;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved "$savedName" to Downloads'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    }
  }

  Future<void> _shareItemLink(DriveFileItem item) async {
    final notifier = ref.read(driveProvider.notifier);
    final url = await notifier.createPublicShareLink(item);
    if (!mounted) return;
    final link = url ?? item.directShareUrl;
    await Clipboard.setData(ClipboardData(text: link));
    try {
      await ShareReceiverBridge.shareText(
        text: link,
        subject: item.name,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Link copied: $link')),
      );
    }
  }

  Future<void> _openInBrowser(DriveFileItem item) async {
    final uri = Uri.tryParse(item.directShareUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _confirmDeletePermanently(DriveFileItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete forever?'),
        content: Text(
          '"${item.name}" will be permanently deleted from Google Drive and cannot be recovered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.rx.danger,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await ref.read(driveProvider.notifier).deletePermanently(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Deleted "${item.name}"' : 'Delete failed')),
    );
  }

  void _showAddActionSheet() {
    final rx = context.rx;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: OneUiCard(
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: rx.textMuted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                ListTile(
                  leading: Icon(Icons.upload_file_rounded, color: rx.accent),
                  title: const Text('Upload files'),
                  subtitle: Text(
                    'Pick any files from device to current folder',
                    style: TextStyle(fontSize: 12, color: rx.textSecondary),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(_pickAndUploadFiles());
                  },
                ),
                ListTile(
                  leading:
                      Icon(Icons.create_new_folder_rounded, color: rx.warning),
                  title: const Text('New folder'),
                  subtitle: Text(
                    'Create a folder in current location',
                    style: TextStyle(fontSize: 12, color: rx.textSecondary),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    unawaited(_showCreateFolderDialog());
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showItemActions(DriveFileItem item) {
    final rx = context.rx;
    final notifier = ref.read(driveProvider.notifier);
    final exportSpec = item.defaultExportSpec;
    final style = _styleForItem(item, rx);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: OneUiCard(
            radius: 26,
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: rx.textMuted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: style.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(style.icon, color: style.color, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                item.typeLabel,
                                if (item.sizeBytes != null)
                                  Formatters.formatBytes(item.sizeBytes!),
                                if (item.modifiedTime != null)
                                  Formatters.formatDate(
                                    item.modifiedTime!.millisecondsSinceEpoch ~/
                                        1000,
                                  ),
                              ].join(' • '),
                              style: TextStyle(
                                fontSize: 12,
                                color: rx.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: rx.border),
                if (item.isFolder && !item.trashed)
                  ListTile(
                    leading: Icon(Icons.folder_open_rounded, color: rx.accent),
                    title: const Text('Open folder'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(notifier.openFolder(item));
                    },
                  ),
                if (!item.isFolder && !item.trashed)
                  ListTile(
                    leading: Icon(Icons.download_rounded, color: rx.accent),
                    title: Text(
                      exportSpec != null
                          ? 'Export & download (${exportSpec.label})'
                          : 'Download to device',
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(_downloadItem(item));
                    },
                  ),
                if (!item.trashed) ...[
                  ListTile(
                    leading: Icon(Icons.share_rounded, color: rx.success),
                    title: const Text('Share public link'),
                    subtitle: Text(
                      'Creates reader link & opens Android share',
                      style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(_shareItemLink(item));
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.open_in_new_rounded, color: rx.textSecondary),
                    title: const Text('Open in Drive / Browser'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(_openInBrowser(item));
                    },
                  ),
                  ListTile(
                    leading: Icon(
                      item.starred
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      color: rx.warning,
                    ),
                    title: Text(
                      item.starred ? 'Remove from Starred' : 'Add to Starred',
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(notifier.toggleStar(item));
                    },
                  ),
                  ListTile(
                    leading:
                        Icon(Icons.drive_file_rename_outline, color: rx.textSecondary),
                    title: const Text('Rename'),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(_showRenameDialog(item));
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_outline_rounded, color: rx.danger),
                    title: Text(
                      'Move to Trash',
                      style: TextStyle(color: rx.danger),
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final ok = await notifier.moveToTrash(item);
                      if (mounted && ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Moved "${item.name}" to Trash')),
                        );
                      }
                    },
                  ),
                ] else ...[
                  ListTile(
                    leading: Icon(Icons.restore_rounded, color: rx.success),
                    title: const Text('Restore from Trash'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      final ok = await notifier.restoreFromTrash(item);
                      if (mounted && ok) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Restored "${item.name}"')),
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_forever_rounded, color: rx.danger),
                    title: Text(
                      'Delete permanently',
                      style: TextStyle(color: rx.danger),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      unawaited(_confirmDeletePermanently(item));
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(googleAuthProvider);
    final drive = ref.watch(driveProvider);
    final notifier = ref.read(driveProvider.notifier);
    final rx = context.rx;
    final authorized = auth.isSignedIn && auth.hasDriveScope;

    return PopScope(
      canPop: !drive.canGoUp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && drive.canGoUp) {
          unawaited(notifier.goUp());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (drive.canGoUp) {
                unawaited(notifier.goUp());
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Google Drive',
                style: AppTheme.headerStyle(
                  fontSize: 20,
                  color: rx.textPrimary,
                ),
              ),
              if (auth.effectiveEmail.isNotEmpty)
                Text(
                  auth.effectiveEmail,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: rx.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          actions: [
            if (authorized) ...[
              PopupMenuButton<DriveSortMode>(
                tooltip: 'Sort files',
                icon: Icon(Icons.sort_rounded, color: rx.textPrimary),
                initialValue: drive.sortMode,
                onSelected: (mode) => unawaited(notifier.setSortMode(mode)),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: DriveSortMode.foldersFirst,
                    child: Text('Folders first (A-Z)'),
                  ),
                  PopupMenuItem(
                    value: DriveSortMode.modifiedNewest,
                    child: Text('Recently modified'),
                  ),
                  PopupMenuItem(
                    value: DriveSortMode.nameAz,
                    child: Text('Name (A-Z)'),
                  ),
                  PopupMenuItem(
                    value: DriveSortMode.largestFirst,
                    child: Text('Size (largest first)'),
                  ),
                ],
              ),
              IconButton(
                tooltip: 'Create or Upload',
                icon: Icon(Icons.add_rounded, color: rx.accent),
                onPressed: _showAddActionSheet,
              ),
            ],
            const SizedBox(width: 4),
          ],
        ),
        floatingActionButton: authorized
            ? FloatingActionButton.extended(
                onPressed: _showAddActionSheet,
                backgroundColor: rx.accent,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add_rounded),
                label: const Text(
                  'Upload / New',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              )
            : null,
        body: !authorized
            ? _buildConnectPrompt(auth, notifier, rx)
            : Column(
                children: [
                  // Search Bar
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                    child: OneUiCard(
                      radius: 20,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.search_rounded,
                            color: rx.textMuted,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              onChanged: notifier.setSearchQuery,
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                filled: false,
                                hintText: 'Search Google Drive files...',
                                contentPadding: EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                            ),
                          ),
                          if (drive.searchQuery.isNotEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: rx.textMuted,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                notifier.setSearchQuery('');
                              },
                            ),
                        ],
                      ),
                    ),
                  ),

                  // Filter Chips
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _FilterChipPill(
                          label: 'My Drive',
                          selected: drive.filterMode == DriveFilterMode.myDrive,
                          onTap: () =>
                              notifier.setFilterMode(DriveFilterMode.myDrive),
                        ),
                        _FilterChipPill(
                          label: 'All Files',
                          selected:
                              drive.filterMode == DriveFilterMode.allFiles,
                          onTap: () =>
                              notifier.setFilterMode(DriveFilterMode.allFiles),
                        ),
                        _FilterChipPill(
                          label: 'Starred',
                          selected: drive.filterMode == DriveFilterMode.starred,
                          onTap: () =>
                              notifier.setFilterMode(DriveFilterMode.starred),
                        ),
                        _FilterChipPill(
                          label: 'Shared',
                          selected:
                              drive.filterMode == DriveFilterMode.sharedWithMe,
                          onTap: () => notifier
                              .setFilterMode(DriveFilterMode.sharedWithMe),
                        ),
                        _FilterChipPill(
                          label: 'Recent',
                          selected: drive.filterMode == DriveFilterMode.recent,
                          onTap: () =>
                              notifier.setFilterMode(DriveFilterMode.recent),
                        ),
                        _FilterChipPill(
                          label: 'Trash',
                          selected: drive.filterMode == DriveFilterMode.trash,
                          onTap: () =>
                              notifier.setFilterMode(DriveFilterMode.trash),
                        ),
                      ],
                    ),
                  ),

                  // Breadcrumbs (when browsing My Drive without active search)
                  if (drive.filterMode == DriveFilterMode.myDrive &&
                      drive.searchQuery.trim().isEmpty)
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
                        itemCount: drive.breadcrumbs.length,
                        separatorBuilder: (_, _) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: rx.textMuted,
                          ),
                        ),
                        itemBuilder: (_, idx) {
                          final crumb = drive.breadcrumbs[idx];
                          final isCurrent =
                              idx == drive.breadcrumbs.length - 1;
                          return GestureDetector(
                            onTap: isCurrent
                                ? null
                                : () => notifier.navigateToBreadcrumb(idx),
                            child: Center(
                              child: Text(
                                crumb.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isCurrent
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isCurrent
                                      ? rx.accent
                                      : rx.textSecondary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                  // Active Transfer Banner
                  if (drive.isTransferring)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: OneUiCard(
                        radius: 16,
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              drive.transferLabel ?? '',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: rx.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: drive.transferProgress,
                                minHeight: 5,
                                backgroundColor: rx.border,
                                valueColor: AlwaysStoppedAnimation(rx.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Quota Summary Strip (subtle, on My Drive root)
                  if (drive.quota != null &&
                      drive.breadcrumbs.length == 1 &&
                      drive.filterMode == DriveFilterMode.myDrive &&
                      drive.searchQuery.trim().isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      child: _DriveQuotaStrip(quota: drive.quota!),
                    ),

                  if (drive.error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: rx.danger.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          drive.error!,
                          style: TextStyle(fontSize: 12.5, color: rx.danger),
                        ),
                      ),
                    ),

                  // Main File Listing
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () => notifier.refresh(),
                      child: drive.isLoading && drive.files.isEmpty
                          ? const Center(child: CircularProgressIndicator())
                          : drive.files.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    SizedBox(
                                      height:
                                          MediaQuery.of(context).size.height *
                                              0.42,
                                      child: Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.folder_off_outlined,
                                              size: 46,
                                              color: rx.textMuted,
                                            ),
                                            const SizedBox(height: 10),
                                            Text(
                                              drive.searchQuery.isNotEmpty
                                                  ? 'No files match "${drive.searchQuery}"'
                                                  : 'No items in this view',
                                              style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w600,
                                                color: rx.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.separated(
                                  controller: _scrollCtrl,
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    6,
                                    16,
                                    100,
                                  ),
                                  itemCount: drive.files.length +
                                      (drive.isLoadingMore ? 1 : 0),
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 8),
                                  itemBuilder: (_, idx) {
                                    if (idx >= drive.files.length) {
                                      return const Padding(
                                        padding: EdgeInsets.all(16),
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                          ),
                                        ),
                                      );
                                    }
                                    final item = drive.files[idx];
                                    return _DriveFileTile(
                                      item: item,
                                      onTap: () {
                                        if (item.isFolder && !item.trashed) {
                                          unawaited(notifier.openFolder(item));
                                        } else {
                                          _showItemActions(item);
                                        }
                                      },
                                      onMoreTap: () => _showItemActions(item),
                                    );
                                  },
                                ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildConnectPrompt(
    GoogleAuthState auth,
    DriveNotifier notifier,
    RexonColors rx,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: OneUiCard(
          radius: 26,
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: const Color(0xFF0F9D58).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.add_to_drive_rounded,
                  color: Color(0xFF0F9D58),
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                auth.isSignedIn
                    ? 'Authorize Google Drive'
                    : 'Sign in with Google',
                style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                auth.isSignedIn
                    ? 'Grant Google Drive access for ${auth.effectiveEmail} to browse folders, upload files, and download from Drive.'
                    : 'Sign in with your Google account to access your Drive storage directly inside Files.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: auth.isBusy
                      ? null
                      : () => unawaited(notifier.authorizeAndLoad()),
                  icon: auth.isBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.verified_user_rounded, size: 18),
                  label: Text(
                    auth.isSignedIn ? 'Connect Google Drive' : 'Google Sign In',
                  ),
                ),
              ),
              if (auth.error != null) ...[
                const SizedBox(height: 12),
                Text(
                  auth.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: rx.danger),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: rx.accent,
        backgroundColor: rx.card,
        side: BorderSide(
          color: selected ? rx.accent : rx.border,
        ),
        labelStyle: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : rx.textSecondary,
        ),
      ),
    );
  }
}

class _DriveQuotaStrip extends StatelessWidget {
  final DriveQuotaInfo quota;

  const _DriveQuotaStrip({required this.quota});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final usedText = Formatters.formatBytes(quota.usageBytes);
    final limitText = quota.limitBytes != null
        ? Formatters.formatBytes(quota.limitBytes!)
        : 'Unlimited';

    return OneUiCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.cloud_done_rounded,
                size: 16,
                color: Color(0xFF0F9D58),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$usedText of $limitText used',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                ),
              ),
              if (quota.limitBytes != null)
                Text(
                  '${(quota.usedRatio * 100).toStringAsFixed(0)}%',
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                ),
            ],
          ),
          if (quota.limitBytes != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: quota.usedRatio,
                minHeight: 5,
                backgroundColor: rx.border,
                valueColor: AlwaysStoppedAnimation(
                  quota.usedRatio > 0.9 ? rx.danger : const Color(0xFF0F9D58),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DriveFileTile extends StatelessWidget {
  final DriveFileItem item;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;

  const _DriveFileTile({
    required this.item,
    required this.onTap,
    required this.onMoreTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final style = _styleForItem(item, rx);

    final metaParts = <String>[
      item.typeLabel,
      if (item.sizeBytes != null) Formatters.formatBytes(item.sizeBytes!),
      if (item.modifiedTime != null)
        Formatters.formatDate(
          item.modifiedTime!.millisecondsSinceEpoch ~/ 1000,
        ),
    ];

    return OneUiCard(
      radius: 20,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: style.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(style.icon, color: style.color, size: 21),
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
                        item.name,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: rx.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (item.starred)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.star_rounded,
                          size: 15,
                          color: rx.warning,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  metaParts.join(' • '),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: rx.textMuted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.more_vert_rounded, color: rx.textMuted, size: 20),
            onPressed: onMoreTap,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

({IconData icon, Color color}) _styleForItem(
  DriveFileItem item,
  RexonColors rx,
) {
  if (item.isFolder) {
    return (icon: Icons.folder_rounded, color: const Color(0xFFF4B400));
  }
  return switch (item.mimeType) {
    kGoogleDocMime => (
        icon: Icons.description_rounded,
        color: const Color(0xFF4285F4),
      ),
    kGoogleSheetMime => (
        icon: Icons.table_chart_rounded,
        color: const Color(0xFF0F9D58),
      ),
    kGoogleSlideMime => (
        icon: Icons.slideshow_rounded,
        color: const Color(0xFFF4B400),
      ),
    'application/pdf' => (
        icon: Icons.picture_as_pdf_rounded,
        color: const Color(0xFFDB4437),
      ),
    _ when item.mimeType.startsWith('image/') => (
        icon: Icons.image_rounded,
        color: const Color(0xFFAB47BC),
      ),
    _ when item.mimeType.startsWith('video/') => (
        icon: Icons.movie_rounded,
        color: const Color(0xFFE53935),
      ),
    _ when item.mimeType.startsWith('audio/') => (
        icon: Icons.audio_file_rounded,
        color: const Color(0xFFFF7043),
      ),
    _ when item.mimeType.contains('zip') || item.mimeType.contains('archive') =>
      (icon: Icons.folder_zip_rounded, color: rx.warning),
    _ => (icon: Icons.insert_drive_file_rounded, color: rx.accent),
  };
}
