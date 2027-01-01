import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/cloud/widgets/upload_dialog.dart';
import 'package:rexon_home/src/features/drive/models/drive_models.dart';
import 'package:rexon_home/src/features/drive/providers/drive_provider.dart';
import 'package:rexon_home/src/features/drive/widgets/drive_transfer_banner.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';
import 'package:rexon_home/src/features/sftp/providers/discovery_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/features/sftp/widgets/connection_dialog.dart';

class SharedIncomingFile {
  final String path;
  final String name;
  final int size;

  const SharedIncomingFile({
    required this.path,
    required this.name,
    required this.size,
  });

  factory SharedIncomingFile.fromMap(Map<Object?, Object?> raw) {
    return SharedIncomingFile(
      path: (raw['path'] as String?) ?? '',
      name: (raw['name'] as String?) ?? 'file',
      size: (raw['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class SharePayload {
  final String target; // 'sftp', 'cloud', or 'choose'
  final List<SharedIncomingFile> files;

  const SharePayload({required this.target, required this.files});
}

class ShareReceiverBridge {
  static const _channel = MethodChannel('rexon_home/share');

  static void listen(void Function(SharePayload payload) onPayload) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShareReceived' && call.arguments is Map) {
        final payload = _parsePayload(call.arguments as Map<Object?, Object?>);
        if (payload != null) onPayload(payload);
      }
    });
  }

  static Future<SharePayload?> getInitialShare() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('getInitialShare');
      if (raw is Map<Object?, Object?>) {
        return _parsePayload(raw);
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> shareText({
    required String text,
    String? subject,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('shareText', {
        'text': text,
        'subject': ?subject,
      });
      return ok ?? false;
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      return false;
    }
  }

  static SharePayload? _parsePayload(Map<Object?, Object?> map) {
    final target = (map['target'] as String?) ?? 'choose';
    final rawFiles = map['files'];
    if (rawFiles is! List) return null;
    final files = rawFiles
        .whereType<Map<Object?, Object?>>()
        .map(SharedIncomingFile.fromMap)
        .where((f) => f.path.isNotEmpty)
        .toList();
    if (files.isEmpty) return null;
    return SharePayload(target: target, files: files);
  }
}

Future<void> handleIncomingSharePayload({
  required BuildContext context,
  required WidgetRef ref,
  required SharePayload payload,
  required void Function(int tabIndex) onSwitchTab,
}) async {
  await BackgroundSyncService.requestNotificationPermission();
  if (!context.mounted) return;

  String target = payload.target;
  if (target == 'choose') {
    final picked = await _showChooseDestinationDialog(context, payload.files);
    if (picked == null || !context.mounted) return;
    target = picked;
  }

  if (target == 'cloud') {
    onSwitchTab(3); // Files tab
    await _handleCloudShare(context, ref, payload.files);
  } else if (target == 'drive') {
    onSwitchTab(3); // Files tab
    await _handleDriveShare(context, ref, payload.files);
  } else if (target == 'sftp') {
    onSwitchTab(3); // Files tab
    await _handleSftpShare(context, ref, payload.files);
  }
}

Future<String?> _showChooseDestinationDialog(
  BuildContext context,
  List<SharedIncomingFile> files,
) {
  final totalBytes = files.fold<int>(0, (sum, f) => sum + f.size);
  final summary = files.length == 1
      ? '${files.first.name} (${Formatters.formatBytes(totalBytes)})'
      : '${files.length} files (${Formatters.formatBytes(totalBytes)})';

  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final rx = ctx.rx;
      return AlertDialog(
        title: Text(
          'Rexon Home Share',
          style: AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: rx.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: rx.border),
              ),
              child: Text(
                summary,
                style: TextStyle(fontSize: 12.5, color: rx.textPrimary),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(ctx).pop('cloud'),
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: const Text('Upload to Cloud'),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: () => Navigator.of(ctx).pop('drive'),
              icon: const Icon(Icons.add_to_drive_rounded, size: 18),
              label: const Text('Upload to Google Drive'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(ctx).pop('sftp'),
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Upload to SFTP'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
}

Future<void> _handleDriveShare(
  BuildContext context,
  WidgetRef ref,
  List<SharedIncomingFile> files,
) async {
  var auth = ref.read(googleAuthProvider);
  if (auth.isRestoring) {
    for (var i = 0; i < 15 && ref.read(googleAuthProvider).isRestoring; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    auth = ref.read(googleAuthProvider);
  }
  if (!context.mounted) return;

  if (!auth.isSignedIn || !auth.hasDriveScope) {
    final ok = await ref.read(driveProvider.notifier).authorizeAndLoad();
    if (!context.mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Google Drive authorization is required to upload shared files.',
          ),
        ),
      );
      return;
    }
  }

  var folders = const <DriveFileItem>[];
  try {
    folders = await ref.read(driveProvider.notifier).fetchUploadTargetFolders();
  } catch (_) {}
  if (!context.mounted) return;

  String selectedFolderId = 'root';
  final totalBytes = files.fold<int>(0, (sum, f) => sum + f.size);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final rx = ctx.rx;
        return AlertDialog(
          title: const Text('Upload to Google Drive'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                files.length == 1
                    ? '${files.first.name} (${Formatters.formatBytes(totalBytes)})'
                    : '${files.length} files (${Formatters.formatBytes(totalBytes)})',
                style: TextStyle(fontSize: 13, color: rx.textPrimary),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: selectedFolderId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Destination folder',
                  prefixIcon: Icon(Icons.folder_outlined, size: 18),
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: 'root',
                    child: Text('My Drive (root)'),
                  ),
                  for (final f in folders)
                    DropdownMenuItem<String>(
                      value: f.id,
                      child: Text(f.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) {
                  if (val != null) {
                    setDialogState(() => selectedFolderId = val);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.add_to_drive_rounded, size: 18),
              label: const Text('Upload'),
            ),
          ],
        );
      },
    ),
  );

  if (confirmed != true || !context.mounted) return;

  final uploadFiles = files.map((f) => File(f.path)).toList();
  final names = files.map((f) => f.name).toList();

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        files.length == 1
            ? 'Uploading "${files.first.name}" to Google Drive...'
            : 'Uploading ${files.length} files to Google Drive...',
      ),
    ),
  );

  try {
    await ref.read(driveProvider.notifier).uploadFiles(
          uploadFiles,
          customNames: names,
          folderId: selectedFolderId,
        );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Uploaded to Google Drive.')),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Google Drive upload failed: $e')),
      );
    }
  }
}

Future<void> _handleCloudShare(
  BuildContext context,
  WidgetRef ref,
  List<SharedIncomingFile> files,
) async {
  var cloudState = ref.read(cloudProvider);
  if (cloudState.isInitializing) {
    for (var i = 0; i < 15 && ref.read(cloudProvider).isInitializing; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    cloudState = ref.read(cloudProvider);
  }
  if (!context.mounted) return;

  if (!cloudState.isAuthenticated) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Sign in to Rexon Cloud first to upload files.')),
    );
    return;
  }

  if (files.length == 1) {
    final first = files.first;
    await showCloudUploadDialog(
      context,
      ref,
      initialFile: File(first.path),
      initialFilename: first.name,
    );
    return;
  }

  // Batch Cloud upload for multiple shared files
  bool isPublic = false;
  bool uploading = false;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (ctx, dialogRef, _) {
        final activeCloudUpload = dialogRef.watch(cloudProvider).activeUpload;
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final rx = ctx.rx;
            return AlertDialog(
              title: const Text('Upload to Rexon Cloud'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${files.length} files (${Formatters.formatBytes(files.fold<int>(0, (s, f) => s + f.size))})',
                    style: TextStyle(fontSize: 13, color: rx.textPrimary),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: rx.accent,
                    title: Text(
                      'Public short links',
                      style: TextStyle(fontSize: 13.5, color: rx.textPrimary),
                    ),
                    value: isPublic,
                    onChanged: uploading
                        ? null
                        : (v) => setDialogState(() => isPublic = v),
                  ),
                  if (uploading) ...[
                    const SizedBox(height: 10),
                    OneUiTransferBanner(
                      label: activeCloudUpload != null
                          ? 'Uploading ${activeCloudUpload.filename}'
                          : 'Preparing upload...',
                      progress: activeCloudUpload?.progress,
                      bytesSent: activeCloudUpload?.sentBytes ?? 0,
                      bytesTotal: activeCloudUpload?.size ?? 0,
                      accentColor: rx.accent,
                      embedded: true,
                    ),
                  ],
                  if (error != null)
                    Text(error!,
                        style: TextStyle(fontSize: 12, color: rx.danger)),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(uploading ? 'Background' : 'Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: uploading
                      ? null
                      : () async {
                          setDialogState(() {
                            uploading = true;
                            error = null;
                          });
                          try {
                            for (final f in files) {
                              await ref
                                  .read(cloudProvider.notifier)
                                  .uploadLocalFile(
                                    file: File(f.path),
                                    filename: f.name,
                                    isPublic: isPublic,
                                  );
                            }
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                      'Uploaded ${files.length} files to Cloud'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (ctx.mounted) {
                              setDialogState(() {
                                uploading = false;
                                error = e.toString();
                              });
                            }
                          }
                        },
                  icon: uploading
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: rx.onAccent),
                        )
                      : const Icon(Icons.cloud_upload_outlined, size: 17),
                  label: Text(uploading ? 'Uploading...' : 'Upload All'),
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

Future<void> _handleSftpShare(
  BuildContext context,
  WidgetRef ref,
  List<SharedIncomingFile> files,
) async {
  final sftpState = ref.read(sftpProvider);
  if (sftpState.status == ConnectionStatus.connected) {
    await _confirmAndStartSftpUpload(
      context,
      ref,
      files: files,
      hostLabel: sftpState.activeHost ?? 'Connected Host',
      defaultPath: sftpState.currentPath,
    );
    return;
  }

  final saved = await CredentialStorage.getSavedConnections();
  final discovered = ref.read(discoveryProvider).hosts;
  if (!context.mounted) return;

  bool connecting = false;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final rx = ctx.rx;
        return AlertDialog(
          title: const Text('Upload to SFTP'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    files.length == 1
                        ? files.first.name
                        : '${files.length} files selected',
                    style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  if (connecting) ...[
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: CircularProgressIndicator(color: rx.accent),
                      ),
                    ),
                  ] else ...[
                    if (saved.isNotEmpty) ...[
                      Text(
                        'Saved hosts',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: rx.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final c in saved)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: rx.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: rx.border),
                          ),
                          child: ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            title: Text(
                              c.label.isNotEmpty ? c.label : c.host,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: rx.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              '${c.username}@${c.host}:${c.port}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: rx.textMuted,
                              ),
                            ),
                            trailing: Icon(Icons.chevron_right_rounded,
                                size: 19, color: rx.textPrimary),
                            onTap: () async {
                              setModalState(() {
                                connecting = true;
                                error = null;
                              });
                              final res = await ref
                                  .read(sftpProvider.notifier)
                                  .connect(
                                    host: c.host,
                                    port: c.port,
                                    username: c.username,
                                    password: c.password,
                                  );
                              if (!ctx.mounted) return;
                              if (res.success) {
                                Navigator.of(ctx).pop();
                                await _confirmAndStartSftpUpload(
                                  context,
                                  ref,
                                  files: files,
                                  hostLabel:
                                      c.label.isNotEmpty ? c.label : c.host,
                                  defaultPath: res.homeDir.isNotEmpty
                                      ? res.homeDir
                                      : '/',
                                );
                              } else {
                                setModalState(() {
                                  connecting = false;
                                  error = res.message;
                                });
                              }
                            },
                          ),
                        ),
                      const SizedBox(height: 8),
                    ],
                    if (discovered.isNotEmpty) ...[
                      Text(
                        'Discovered LAN hosts',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: rx.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final h in discovered.take(4))
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: rx.card,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: rx.border),
                          ),
                          child: ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            title: Text(
                              h.hostname.isNotEmpty ? h.hostname : h.ip,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: rx.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              '${h.ip} • ${h.responseMs}ms',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: rx.textMuted,
                              ),
                            ),
                            onTap: () async {
                              Navigator.of(ctx).pop();
                              await _connectManualThenUpload(
                                  context, ref, files,
                                  initialHost: h.ip);
                            },
                          ),
                        ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 6),
                      Text(error!,
                          style: TextStyle(fontSize: 12, color: rx.danger)),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _connectManualThenUpload(context, ref, files);
                      },
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Connect other host'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: connecting ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> _connectManualThenUpload(
  BuildContext context,
  WidgetRef ref,
  List<SharedIncomingFile> files, {
  String? initialHost,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => ConnectionDialog(
      initialHost: initialHost,
      onConnected: () {
        final sftpState = ref.read(sftpProvider);
        Future.microtask(() {
          if (context.mounted) {
            _confirmAndStartSftpUpload(
              context,
              ref,
              files: files,
              hostLabel: sftpState.activeHost ?? 'SFTP Server',
              defaultPath: sftpState.currentPath,
            );
          }
        });
      },
    ),
  );
}

Future<void> _confirmAndStartSftpUpload(
  BuildContext context,
  WidgetRef ref, {
  required List<SharedIncomingFile> files,
  required String hostLabel,
  required String defaultPath,
}) async {
  final pathCtrl = TextEditingController(text: defaultPath);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final rx = ctx.rx;
      return AlertDialog(
        title: const Text('Confirm SFTP upload'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Host: $hostLabel',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: rx.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              files.length == 1
                  ? '${files.first.name} (${Formatters.formatBytes(files.first.size)})'
                  : '${files.length} files (${Formatters.formatBytes(files.fold<int>(0, (s, f) => s + f.size))})',
              style: TextStyle(fontSize: 12, color: rx.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: pathCtrl,
              style: TextStyle(fontSize: 13, color: rx.textPrimary),
              decoration: const InputDecoration(
                labelText: 'Remote directory',
                prefixIcon: Icon(Icons.folder_outlined, size: 18),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.upload_rounded, size: 17),
            label: const Text('Upload'),
          ),
        ],
      );
    },
  );

  final remoteDirText = pathCtrl.text.trim();
  pathCtrl.dispose();
  if (confirmed != true) return;

  final remoteDir = remoteDirText.isEmpty ? '/' : remoteDirText;
  for (final f in files) {
    ref.read(transferProvider.notifier).startUpload(
          localPath: f.path,
          remotePath: remoteDir,
          fileName: Formatters.sanitizePathSegment(f.name),
        );
  }

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('Uploading ${files.length} file(s) to $remoteDir')),
    );
  }
}

