import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/share_upload_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/cloud/widgets/api_keys_sheet.dart';
import 'package:rexon_home/src/features/cloud/widgets/cloud_auth_view.dart';
import 'package:rexon_home/src/features/cloud/widgets/cloud_file_tile.dart';
import 'package:rexon_home/src/features/cloud/widgets/cloud_storage_card.dart';
import 'package:rexon_home/src/features/cloud/widgets/upload_dialog.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';

class CloudScreen extends ConsumerStatefulWidget {
  const CloudScreen({super.key});

  @override
  ConsumerState<CloudScreen> createState() => _CloudScreenState();
}

class _CloudScreenState extends ConsumerState<CloudScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showEditDialog(CloudFileItem item) async {
    final nameCtrl = TextEditingController(text: item.filename);
    final slugCtrl = TextEditingController(text: item.slug);
    String? err;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: const Text('Edit file details'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Filename'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: slugCtrl,
                  decoration: const InputDecoration(labelText: 'Short slug'),
                ),
                if (err != null) ...[
                  const SizedBox(height: 10),
                  Text(err!,
                      style: TextStyle(color: ctx.rx.danger, fontSize: 12.5)),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  try {
                    await ref.read(cloudProvider.notifier).renameAndEditSlug(
                          item: item,
                          filename: nameCtrl.text.trim(),
                          slug: slugCtrl.text.trim(),
                        );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  } catch (e) {
                    setModalState(() => err = e.toString());
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      );
    } finally {
      nameCtrl.dispose();
      slugCtrl.dispose();
    }
  }

  Future<void> _confirmDelete(CloudFileItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete cloud file?'),
        content: Text(
          'This will permanently remove "${item.filename}" (/${item.slug}) from Cloudflare R2.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: ctx.rx.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok == true) {
      try {
        await ref.read(cloudProvider.notifier).deleteFile(item);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Delete failed: $e')),
          );
        }
      }
    }
  }

  Future<void> _downloadFile(CloudFileItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text('Downloading "${item.filename}"...')),
    );
    try {
      final path = await ref.read(cloudProvider.notifier).downloadToDevice(item);
      ref.read(localStorageProvider.notifier).initLocalDirectory();
      messenger.showSnackBar(
        SnackBar(content: Text('Saved to $path')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cloudState = ref.watch(cloudProvider);
    final baseUrl = ref.watch(settingsProvider).normalizedCloudUrl;
    final rx = context.rx;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: Navigator.canPop(context) ? 4 : 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Rexon Cloud',
              style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
            ),
            if (cloudState.isAuthenticated)
              Text(
                '${cloudState.totalCount} stored files',
                style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
              ),
          ],
        ),
        actions: [
          if (cloudState.isAuthenticated) ...[
            if (cloudState.authMode == CloudAuthMode.session)
              IconButton(
                tooltip: 'API Keys',
                icon: Icon(Icons.vpn_key_outlined, color: rx.accent),
                onPressed: () {
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const ApiKeysSheet(),
                  );
                },
              ),
            IconButton(
              tooltip: 'Refresh',
              icon: Icon(Icons.refresh_rounded, color: rx.textPrimary),
              onPressed: () => ref.read(cloudProvider.notifier).refreshAll(),
            ),
            IconButton(
              tooltip: 'Sign out',
              icon: Icon(Icons.logout_rounded, color: rx.textSecondary),
              onPressed: () => ref.read(cloudProvider.notifier).signOut(),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
      body: cloudState.isInitializing
          ? Center(child: CircularProgressIndicator(color: rx.accent))
          : !cloudState.isAuthenticated
              ? const CloudAuthView()
              : RefreshIndicator(
                  onRefresh: () =>
                      ref.read(cloudProvider.notifier).refreshAll(),
                  color: rx.accent,
                  backgroundColor: rx.surface,
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        sliver: SliverList.list(
                          children: [
                            CloudStorageCard(
                              state: cloudState,
                              onUpload: () =>
                                  showCloudUploadDialog(context, ref),
                            ),

                            if (cloudState.uploads.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              for (final u in cloudState.uploads)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: OneUiCard(
                                    radius: 20,
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                u.filename,
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: rx.textPrimary,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            Text(
                                              u.error != null
                                                  ? 'Failed'
                                                  : u.isComplete
                                                      ? 'Done'
                                                      : (u.progress != null
                                                          ? '${(u.progress! * 100).round()}%'
                                                          : 'Uploading...'),
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: u.error != null
                                                    ? rx.danger
                                                    : u.isComplete
                                                        ? rx.success
                                                        : rx.accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (!u.isComplete) ...[
                                          if (u.size > 0) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              '${Formatters.formatBytes(u.sentBytes)} / ${Formatters.formatBytes(u.size)}',
                                              style: TextStyle(
                                                fontFamily: AppTheme.monoFont,
                                                fontSize: 11,
                                                color: rx.textMuted,
                                              ),
                                            ),
                                          ],
                                          const SizedBox(height: 8),
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            child: LinearProgressIndicator(
                                              value: u.progress,
                                              minHeight: 5,
                                              backgroundColor: rx.card,
                                              color: rx.accent,
                                            ),
                                          ),
                                        ],
                                        if (u.error != null) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            u.error!,
                                            style: TextStyle(
                                                fontSize: 12, color: rx.danger),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                            ],

                            const SizedBox(height: 14),
                            TextField(
                              controller: _searchCtrl,
                              onChanged: (v) =>
                                  ref.read(cloudProvider.notifier).setQuery(v),
                              style: TextStyle(
                                  fontSize: 13.5, color: rx.textPrimary),
                              decoration: InputDecoration(
                                hintText: 'Search filename or slug...',
                                prefixIcon:
                                    const Icon(Icons.search_rounded, size: 19),
                                suffixIcon: cloudState.query.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear_rounded,
                                            size: 17),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          ref
                                              .read(cloudProvider.notifier)
                                              .setQuery('');
                                        },
                                      )
                                    : null,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: rx.surface,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: rx.border),
                              ),
                              child: Row(
                                children: [
                                  for (final seg in const [
                                    (value: 'all', label: 'All'),
                                    (value: 'public', label: 'Public'),
                                    (value: 'private', label: 'Private'),
                                  ])
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () => ref
                                            .read(cloudProvider.notifier)
                                            .setVisibilityFilter(seg.value),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 160),
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 9),
                                          decoration: BoxDecoration(
                                            color: cloudState.visibilityFilter ==
                                                    seg.value
                                                ? rx.accent
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            seg.label,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight:
                                                  cloudState.visibilityFilter ==
                                                          seg.value
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                              color:
                                                  cloudState.visibilityFilter ==
                                                          seg.value
                                                      ? rx.onAccent
                                                      : rx.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            if (cloudState.error != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  cloudState.error!,
                                  style:
                                      TextStyle(color: rx.danger, fontSize: 13),
                                ),
                              ),

                            if (cloudState.isLoading &&
                                cloudState.files.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(36),
                                child: Center(
                                  child: CircularProgressIndicator(
                                      color: rx.accent),
                                ),
                              )
                            else if (cloudState.filteredFiles.isEmpty)
                              OneUiCard(
                                padding: const EdgeInsets.all(36),
                                child: Column(
                                  children: [
                                    Icon(Icons.cloud_off_rounded,
                                        size: 44, color: rx.textMuted),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No files match this filter',
                                      style: TextStyle(
                                          fontSize: 13.5,
                                          color: rx.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!(cloudState.isLoading && cloudState.files.isEmpty) &&
                          cloudState.filteredFiles.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                          sliver: SliverList.builder(
                            itemCount: cloudState.filteredFiles.length,
                            itemBuilder: (context, i) {
                              final files = cloudState.filteredFiles;
                              final item = files[i];
                              final isFirst = i == 0;
                              final isLast = i == files.length - 1;
                              final radius = BorderRadius.vertical(
                                top: isFirst
                                    ? const Radius.circular(24)
                                    : Radius.zero,
                                bottom: isLast
                                    ? const Radius.circular(24)
                                    : Radius.zero,
                              );
                              return DecoratedBox(
                                decoration: BoxDecoration(
                                  color: rx.surface,
                                  borderRadius: radius,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!isFirst)
                                      Divider(
                                        height: 1,
                                        indent: 66,
                                        endIndent: 16,
                                        color: rx.border,
                                      ),
                                    Padding(
                                      padding: EdgeInsets.only(
                                        top: isFirst ? 6 : 0,
                                        bottom: isLast ? 6 : 0,
                                      ),
                                      child: CloudFileTile(
                                        item: item,
                                        baseUrl: baseUrl,
                                        onShareLink: () =>
                                            ShareReceiverBridge.shareText(
                                          text: item.resolvedUrl(baseUrl),
                                          subject: item.filename,
                                        ),
                                        onCopyLink: () {
                                          final url = item.resolvedUrl(baseUrl);
                                          Clipboard.setData(
                                              ClipboardData(text: url));
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                                content: Text('Copied $url')),
                                          );
                                        },
                                        onOpenInBrowser: () =>
                                            Formatters.safeLaunchExternalUrl(
                                          item.resolvedUrl(baseUrl),
                                        ),
                                        onDownload: () => _downloadFile(item),
                                        onToggleVisibility: () => ref
                                            .read(cloudProvider.notifier)
                                            .toggleVisibility(item),
                                        onEdit: () => _showEditDialog(item),
                                        onDelete: () => _confirmDelete(item),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        )
                      else
                        const SliverToBoxAdapter(
                          child: SizedBox(height: 32),
                        ),
                    ],
                  ),
                ),
    );
  }
}
