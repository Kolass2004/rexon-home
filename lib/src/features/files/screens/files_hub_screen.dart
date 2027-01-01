import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/share_upload_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/cloud/screens/cloud_screen.dart';
import 'package:rexon_home/src/features/cloud/widgets/upload_dialog.dart';
import 'package:rexon_home/src/features/drive/providers/drive_provider.dart';
import 'package:rexon_home/src/features/drive/screens/google_drive_screen.dart';
import 'package:rexon_home/src/features/drive/widgets/drive_transfer_banner.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/discovery_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/features/sftp/screens/sftp_tab_screen.dart';
import 'package:rexon_home/src/features/sftp/screens/transfer_manager_screen.dart';
import 'package:rexon_home/src/features/sftp/widgets/file_icon_helper.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class FilesHubScreen extends ConsumerWidget {
  final String? sftpPrefillHost;
  final String? sftpPrefillLabel;
  final VoidCallback? onPrefillConsumed;
  final ValueChanged<FileNode>? onUploadLocalToCloud;

  const FilesHubScreen({
    super.key,
    this.sftpPrefillHost,
    this.sftpPrefillLabel,
    this.onPrefillConsumed,
    this.onUploadLocalToCloud,
  });

  void _openCloud(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CloudScreen()),
    );
  }

  void _openDrive(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const GoogleDriveScreen()),
    );
  }

  Future<void> _quickUploadDrive(BuildContext context, WidgetRef ref) async {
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
          .uploadFiles(files, customNames: names, folderId: 'root');
      if (!context.mounted) return;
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
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Drive upload failed: $e')),
      );
    }
  }

  void _openSftp(
    BuildContext context, {
    String? host,
    String? label,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SftpTabScreen(
          prefillHost: host ?? sftpPrefillHost,
          prefillLabel: label ?? sftpPrefillLabel,
          onPrefillConsumed: onPrefillConsumed,
          onUploadLocalToCloud: onUploadLocalToCloud,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(cloudProvider);
    final auth = ref.watch(
      googleAuthProvider.select((a) => (
            isSignedIn: a.isSignedIn,
            hasDriveScope: a.hasDriveScope,
            effectiveEmail: a.effectiveEmail,
          )),
    );
    final drive = ref.watch(driveProvider);
    final sftp = ref.watch(sftpProvider);
    final discovery = ref.watch(discoveryProvider);
    final transfers = ref.watch(transferProvider);
    final local = ref.watch(
      localStorageProvider.select((s) => (
            files: s.files,
            currentPath: s.currentPath,
            isLoading: s.isLoading,
          )),
    );
    final baseUrl = ref.watch(
      settingsProvider.select((s) => s.normalizedCloudUrl),
    );
    final rx = context.rx;
    final isDark = context.isDark;

    final driveAuthorized = auth.isSignedIn && auth.hasDriveScope;
    final driveQuota = drive.quota;
    final driveUsedRatio = driveQuota?.usedRatio ?? 0.0;

    final cloudSummary = cloud.summary;
    final cloudUsed = cloudSummary?.userBytes ?? cloud.totalBytes;
    final cloudCount = cloudSummary?.userFiles ?? cloud.totalCount;
    final cloudQuota = cloudSummary?.quotaBytes ?? 0;
    final cloudPublic = cloudSummary?.userPublic ??
        cloud.files.where((f) => f.isPublic).length;
    final cloudPrivate = cloudSummary?.userPrivate ??
        cloud.files.where((f) => !f.isPublic).length;
    final cloudRatio = cloudQuota > 0
        ? ((cloudSummary?.bucketBytes ?? cloudUsed) / cloudQuota)
            .clamp(0.0, 1.0)
        : 0.0;
    final cloudReady = cloud.isAuthenticated;

    final sftpConnected = sftp.status == ConnectionStatus.connected;
    final activeTransfers = transfers.activeCount;
    final hostsCount = discovery.hosts.length;

    final recentCloudFiles = cloud.files.take(4).toList();
    final localVisible =
        local.files.where((f) => !f.name.startsWith('.')).toList();
    final localFilesOnly = localVisible.where((f) => !f.isDir).toList();
    final localFoldersCount = localVisible.where((f) => f.isDir).length;
    final localTotalBytes =
        localFilesOnly.fold<int>(0, (sum, f) => sum + f.size.toInt());
    final recentLocal = localVisible.take(4).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          'Files',
          style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
        ),
        actions: [
          if (cloudReady)
            IconButton(
              tooltip: 'Quick upload to Cloud',
              icon: Icon(Icons.cloud_upload_outlined, color: rx.accent),
              onPressed: () => showCloudUploadDialog(context, ref),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        color: rx.accent,
        backgroundColor: rx.surface,
        onRefresh: () async {
          await Future.wait([
            if (cloudReady) ref.read(cloudProvider.notifier).refreshAll(),
            if (driveAuthorized) ref.read(driveProvider.notifier).refresh(),
            ref.read(discoveryProvider.notifier).startScan(),
            ref.read(localStorageProvider.notifier).initLocalDirectory(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
          children: [
            // ── 1. Rexon Cloud Hero Card ──────────────────────────────────
            OneUiCard(
              radius: 26,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color:
                              rx.surface.withValues(alpha: isDark ? 0.56 : 0.8),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          Icons.cloud_outlined,
                          size: 25,
                          color: rx.accent,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rexon Cloud',
                              style: AppTheme.headerStyle(
                                fontSize: 18,
                                color: rx.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              cloudReady
                                  ? '${Formatters.formatBytes(cloudUsed)} used • $cloudCount file${cloudCount == 1 ? '' : 's'}'
                                  : baseUrl,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: rx.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: rx.surface.withValues(
                              alpha: isDark ? 0.62 : 0.85),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          cloudReady
                              ? (cloud.authMode == CloudAuthMode.apiKey
                                  ? 'API Key'
                                  : 'Online')
                              : 'Offline',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: cloudReady ? rx.success : rx.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (cloudReady) ...[
                    if (cloudQuota > 0) ...[
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: cloudRatio.clamp(0.02, 1.0),
                          minHeight: 5,
                          backgroundColor:
                              rx.surface.withValues(alpha: 0.45),
                          color: rx.accent,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _MiniGlassStat(
                            label: 'Total',
                            value: '$cloudCount',
                            dotColor: rx.accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniGlassStat(
                            label: 'Public',
                            value: '$cloudPublic',
                            dotColor: rx.success,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniGlassStat(
                            label: 'Private',
                            value: '$cloudPrivate',
                            dotColor: rx.warning,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (cloud.activeUpload != null) ...[
                    const SizedBox(height: 14),
                    OneUiTransferBanner(
                      label: 'Uploading ${cloud.activeUpload!.filename}',
                      progress: cloud.activeUpload!.progress,
                      bytesSent: cloud.activeUpload!.sentBytes,
                      bytesTotal: cloud.activeUpload!.size,
                      accentColor: rx.accent,
                      embedded: true,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openCloud(context),
                          icon: const Icon(Icons.cloud_done_outlined, size: 18),
                          label: const Text('Open Cloud'),
                        ),
                      ),
                      if (cloudReady) ...[
                        const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          onPressed: () => showCloudUploadDialog(context, ref),
                          style: FilledButton.styleFrom(
                            backgroundColor: rx.surface.withValues(
                                alpha: isDark ? 0.65 : 0.85),
                            foregroundColor: rx.accent,
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                          ),
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: const Text('Upload'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // ── 2. Google Drive Card ──────────────────────────────────────
            OneUiCard(
              radius: 26,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF0F9D58).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.add_to_drive_rounded,
                          size: 25,
                          color: Color(0xFF0F9D58),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Google Drive',
                              style: AppTheme.headerStyle(
                                fontSize: 18,
                                color: rx.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              driveAuthorized
                                  ? (auth.effectiveEmail.isNotEmpty
                                      ? auth.effectiveEmail
                                      : 'Drive API v3 connected')
                                  : (auth.isSignedIn
                                      ? 'Tap to authorize Drive access'
                                      : 'Sign in with Google account'),
                              style: TextStyle(
                                fontSize: 12.5,
                                color: rx.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: (driveAuthorized
                                  ? const Color(0xFF0F9D58)
                                  : rx.warning)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          driveAuthorized ? 'Connected' : 'Setup',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: driveAuthorized
                                ? const Color(0xFF0F9D58)
                                : rx.warning,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (driveQuota != null) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text(
                          '${Formatters.formatBytes(driveQuota.usageBytes)} used',
                          style: TextStyle(
                            fontFamily: AppTheme.monoFont,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: rx.textPrimary,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          driveQuota.limitBytes != null
                              ? '${Formatters.formatBytes(driveQuota.limitBytes!)} total'
                              : 'Unlimited',
                          style: TextStyle(
                            fontSize: 12,
                            color: rx.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (driveQuota.limitBytes != null) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: driveUsedRatio,
                          minHeight: 6,
                          backgroundColor: rx.border,
                          valueColor: AlwaysStoppedAnimation(
                            driveUsedRatio > 0.9
                                ? rx.danger
                                : const Color(0xFF0F9D58),
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (drive.isTransferring) ...[
                    const SizedBox(height: 14),
                    DriveTransferBanner(drive: drive, embedded: true),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _openDrive(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F9D58),
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.folder_shared_rounded, size: 18),
                          label: Text(
                            driveAuthorized ? 'Open Drive' : 'Connect Drive',
                          ),
                        ),
                      ),
                      if (driveAuthorized) ...[
                        const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          onPressed: drive.isTransferring
                              ? null
                              : () =>
                                  unawaited(_quickUploadDrive(context, ref)),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F9D58)
                                .withValues(alpha: 0.14),
                            foregroundColor: const Color(0xFF0F9D58),
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                          ),
                          icon: const Icon(Icons.upload_rounded, size: 18),
                          label: const Text('Upload'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // ── 3. SFTP Servers Card ──────────────────────────────────────
            OneUiCard(
              radius: 26,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: (sftpConnected ? rx.success : rx.accent)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          sftpConnected
                              ? Icons.dns_rounded
                              : Icons.terminal_rounded,
                          size: 24,
                          color: sftpConnected ? rx.success : rx.accent,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'SFTP',
                              style: AppTheme.headerStyle(
                                fontSize: 18,
                                color: rx.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              sftpConnected
                                  ? '${sftp.activeUser ?? 'root'}@${sftp.activeHost ?? 'server'} • ${sftp.currentPath}'
                                  : discovery.isScanning
                                      ? 'Scanning local network...'
                                      : '${discovery.localIp ?? 'LAN'} • $hostsCount host${hostsCount == 1 ? '' : 's'} reachable',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: rx.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: (sftpConnected
                                  ? rx.success
                                  : activeTransfers > 0
                                      ? rx.accent
                                      : rx.textMuted)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          sftpConnected
                              ? 'Connected'
                              : (activeTransfers > 0
                                  ? '$activeTransfers active'
                                  : 'Ready'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: sftpConnected
                                ? rx.success
                                : activeTransfers > 0
                                    ? rx.accent
                                    : rx.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!sftpConnected && discovery.hosts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: discovery.hosts.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final h = discovery.hosts[idx];
                          final name = h.hostname.isNotEmpty
                              ? h.hostname
                              : h.ip;
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () => _openSftp(
                              context,
                              host: h.ip,
                              label: name,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(
                                color: rx.card,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: rx.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: h.responseMs.toInt() <= 40
                                          ? rx.success
                                          : rx.warning,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '$name • ${h.responseMs}ms',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: rx.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: () => _openSftp(context),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(sftpConnected ? 'Browse SFTP' : 'Open SFTP'),
                  ),
                ],
              ),
            ),

            // ── 3. Active / Recent Transfers Strip (if any) ───────────────
            if (transfers.transfers.isNotEmpty) ...[
              const SizedBox(height: 14),
              OneUiCard(
                radius: 22,
                onTap: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const TransferManagerSheet(),
                  );
                },
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: (activeTransfers > 0 ? rx.accent : rx.success)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        activeTransfers > 0
                            ? Icons.sync_rounded
                            : Icons.check_circle_outline_rounded,
                        color: activeTransfers > 0 ? rx.accent : rx.success,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            activeTransfers > 0
                                ? 'Transferring $activeTransfers file${activeTransfers == 1 ? '' : 's'} • ${Formatters.formatSpeed(transfers.totalSpeedBytesPerSec)}'
                                : 'SFTP transfers completed',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${transfers.transfers.length} item${transfers.transfers.length == 1 ? '' : 's'} in transfer history',
                            style: TextStyle(
                                fontSize: 12, color: rx.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: rx.textMuted),
                  ],
                ),
              ),
            ],

            // ── 4. Recent Cloud Files ─────────────────────────────────────
            if (recentCloudFiles.isNotEmpty) ...[
              const SizedBox(height: 20),
              _HubSectionHeader(
                icon: Icons.history_rounded,
                title: 'Recent cloud files',
                actionLabel: 'See all',
                onAction: () => _openCloud(context),
              ),
              const SizedBox(height: 10),
              OneUiCard(
                radius: 24,
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (var i = 0; i < recentCloudFiles.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 66,
                          endIndent: 16,
                          color: rx.border,
                        ),
                      _RecentCloudRow(
                        item: recentCloudFiles[i],
                        onTap: () => Formatters.safeLaunchExternalUrl(
                          recentCloudFiles[i].resolvedUrl(baseUrl),
                        ),
                        onShare: () => ShareReceiverBridge.shareText(
                          text: recentCloudFiles[i].resolvedUrl(baseUrl),
                          subject: recentCloudFiles[i].filename,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            // ── 5. Device Storage / Downloads Summary ─────────────────────
            const SizedBox(height: 20),
            _HubSectionHeader(
              icon: Icons.phone_android_rounded,
              title: 'Device storage',
              actionLabel: Formatters.formatBytes(localTotalBytes),
              onAction: null,
            ),
            const SizedBox(height: 10),
            OneUiCard(
              radius: 24,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: rx.accentSoft,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(Icons.download_for_offline_outlined,
                              size: 20, color: rx.accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                local.currentPath.isEmpty
                                    ? 'Downloads'
                                    : local.currentPath.split('/').last,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: rx.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${localFilesOnly.length} file${localFilesOnly.length == 1 ? '' : 's'} • $localFoldersCount folder${localFoldersCount == 1 ? '' : 's'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rx.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: rx.card,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            Formatters.formatBytes(localTotalBytes),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (recentLocal.isNotEmpty) ...[
                    Divider(
                        height: 1, indent: 16, endIndent: 16, color: rx.border),
                    for (var i = 0; i < recentLocal.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          indent: 66,
                          endIndent: 16,
                          color: rx.border,
                        ),
                      _LocalPreviewRow(
                        node: recentLocal[i],
                        onUploadToCloud:
                            (!recentLocal[i].isDir && onUploadLocalToCloud != null)
                                ? () => onUploadLocalToCloud!(recentLocal[i])
                                : null,
                      ),
                    ],
                  ] else if (local.isLoading)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: rx.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniGlassStat extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;

  const _MiniGlassStat({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: rx.surface.withValues(alpha: isDark ? 0.56 : 0.78),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: rx.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: rx.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _HubSectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _HubSectionHeader({
    required this.icon,
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: rx.accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: AppTheme.headerStyle(
                fontSize: 15.5,
                color: rx.textPrimary,
              ),
            ),
          ),
          if (actionLabel != null)
            onAction != null
                ? InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onAction,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      child: Text(
                        '$actionLabel →',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: rx.accent,
                        ),
                      ),
                    ),
                  )
                : Text(
                    actionLabel!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: rx.textMuted,
                    ),
                  ),
        ],
      ),
    );
  }
}

class _RecentCloudRow extends StatelessWidget {
  final CloudFileItem item;
  final VoidCallback onTap;
  final VoidCallback onShare;

  const _RecentCloudRow({
    required this.item,
    required this.onTap,
    required this.onShare,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final icon = FileIconHelper.getIcon(item.filename, false);
    final iconColor = FileIconHelper.getColor(item.filename, false);
    final visColor = item.isPublic ? rx.success : rx.warning;

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.filename,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: rx.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        '${Formatters.formatBytes(item.size)} • /${item.slug}',
                        style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
                      ),
                      if (item.downloads > 0) ...[
                        Text(
                          ' • ${item.downloads} dl',
                          style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: visColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                item.isPublic ? 'Pub' : 'Prv',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: visColor,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Share link',
              icon: Icon(Icons.share_rounded, size: 18, color: rx.accent),
              onPressed: onShare,
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalPreviewRow extends StatelessWidget {
  final FileNode node;
  final VoidCallback? onUploadToCloud;

  const _LocalPreviewRow({
    required this.node,
    this.onUploadToCloud,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final icon = FileIconHelper.getIcon(node.name, node.isDir);
    final iconColor = FileIconHelper.getColor(node.name, node.isDir);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: iconColor, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: rx.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  node.isDir
                      ? 'Folder • ${Formatters.formatDate(node.modifiedTimestamp)}'
                      : '${Formatters.formatBytes(node.size.toInt())} • ${Formatters.formatDate(node.modifiedTimestamp)}',
                  style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (onUploadToCloud != null)
            IconButton(
              tooltip: 'Upload to Cloud',
              icon: Icon(Icons.cloud_upload_outlined,
                  size: 18, color: rx.accent),
              onPressed: onUploadToCloud,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
