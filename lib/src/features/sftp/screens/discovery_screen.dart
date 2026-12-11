import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';
import 'package:rexon_home/src/features/sftp/providers/discovery_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/widgets/connection_dialog.dart';

class DiscoveryScreen extends ConsumerStatefulWidget {
  final VoidCallback onConnected;
  final String? prefillHost;
  final String? prefillLabel;
  final VoidCallback? onPrefillConsumed;

  const DiscoveryScreen({
    super.key,
    required this.onConnected,
    this.prefillHost,
    this.prefillLabel,
    this.onPrefillConsumed,
  });

  @override
  ConsumerState<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends ConsumerState<DiscoveryScreen> {
  List<ConnectionConfig> _savedConnections = [];
  bool _storageGranted = true;

  @override
  void initState() {
    super.initState();
    _loadSavedConnections();
    _checkStoragePermission();
    Future.microtask(() {
      ref.read(discoveryProvider.notifier).startScan();
      _maybeOpenPrefill();
    });
  }

  @override
  void didUpdateWidget(covariant DiscoveryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prefillHost != null &&
        widget.prefillHost != oldWidget.prefillHost) {
      Future.microtask(_maybeOpenPrefill);
    }
  }

  void _maybeOpenPrefill() {
    final host = widget.prefillHost;
    if (host == null || host.isEmpty || !mounted) return;
    final label = widget.prefillLabel;
    widget.onPrefillConsumed?.call();
    _showConnectDialog(initialHost: host, initialLabel: label);
  }

  Future<void> _checkStoragePermission() async {
    final storage = await Permission.storage.isGranted;
    final manage = await Permission.manageExternalStorage.isGranted;
    if (mounted) {
      setState(() => _storageGranted = storage || manage);
    }
  }

  Future<void> _requestStoragePermission() async {
    var status = await Permission.storage.request();
    if (!status.isGranted) {
      status = await Permission.manageExternalStorage.request();
    }
    if (mounted) {
      setState(() => _storageGranted = status.isGranted);
      if (status.isGranted) {
        ref.read(localStorageProvider.notifier).initLocalDirectory();
      }
    }
  }

  Future<void> _loadSavedConnections() async {
    final list = await CredentialStorage.getSavedConnections();
    if (mounted) {
      setState(() => _savedConnections = list);
    }
    final synced = await CredentialStorage.syncWithFirebase();
    if (mounted) {
      setState(() => _savedConnections = synced);
    }
  }

  void _showConnectDialog({String? initialHost, String? initialLabel}) {
    showDialog(
      context: context,
      builder: (context) => ConnectionDialog(
        initialHost: initialHost,
        initialLabel: initialLabel,
        onConnected: () {
          _loadSavedConnections();
          widget.onConnected();
        },
      ),
    );
  }

  Color _pingColor(RexonColors rx, int ms) {
    if (ms <= 40) return rx.success;
    if (ms <= 100) return rx.warning;
    return rx.danger;
  }

  @override
  Widget build(BuildContext context) {
    final discoveryState = ref.watch(discoveryProvider);
    final rx = context.rx;
    final isDark = context.isDark;
    final isOnline =
        discoveryState.localIp != null && discoveryState.localIp!.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: Navigator.canPop(context) ? 4 : 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Files & SFTP',
              style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
            ),
            Text(
              discoveryState.isScanning
                  ? 'Scanning LAN subnet...'
                  : '${discoveryState.hosts.length} SSH hosts reachable',
              style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: Icon(
              discoveryState.isScanning
                  ? Icons.stop_rounded
                  : Icons.refresh_rounded,
              color: rx.textPrimary,
            ),
            tooltip: discoveryState.isScanning ? 'Stop Scan' : 'Rescan Network',
            onPressed: () {
              if (discoveryState.isScanning) {
                ref.read(discoveryProvider.notifier).stopScan();
              } else {
                ref.read(discoveryProvider.notifier).startScan();
              }
            },
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          if (!_storageGranted)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: OneUiCard(
                  radius: 20,
                  color: rx.warning.withValues(alpha: 0.12),
                  border: BorderSide(color: rx.warning.withValues(alpha: 0.45)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.sd_card_alert_outlined,
                          color: rx.warning, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Storage access required for local file transfers',
                          style:
                              TextStyle(fontSize: 12.5, color: rx.textPrimary),
                        ),
                      ),
                      TextButton(
                        onPressed: _requestStoragePermission,
                        child: const Text('Allow'),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // LAN Hero Card
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: OneUiCard(
                radius: 26,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
                ),
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color:
                                rx.surface.withValues(alpha: isDark ? 0.55 : 0.8),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Center(
                            child: discoveryState.isScanning
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: rx.accent,
                                    ),
                                  )
                                : Icon(
                                    isOnline
                                        ? Icons.wifi_rounded
                                        : Icons.wifi_off_rounded,
                                    size: 24,
                                    color: isOnline ? rx.success : rx.danger,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                discoveryState.localIp ?? 'Offline',
                                style: AppTheme.headerStyle(
                                  fontSize: 20,
                                  color: rx.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                discoveryState.isScanning
                                    ? 'Probing subnet port 22...'
                                    : (discoveryState.error ??
                                        'Local Wi-Fi interface'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rx.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _showConnectDialog(),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            minimumSize: const Size(0, 38),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('Manual',
                              style: TextStyle(fontSize: 12.5)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _LanPill(
                            icon: Icons.radar_rounded,
                            label: '${discoveryState.hosts.length} LAN',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _LanPill(
                            icon: Icons.bookmark_outline_rounded,
                            label: '${_savedConnections.length} Saved',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _LanPill(
                            icon: Icons.dns_outlined,
                            label: 'HomeSrv',
                            accent: true,
                            onTap: () => _showConnectDialog(
                              initialHost: 'homeserver.rexonspace.in',
                              initialLabel: 'Rexon Home Server',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Saved Connections (on top)
          if (_savedConnections.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                child: _SftpSectionHeader(
                  icon: Icons.bookmark_outline_rounded,
                  title: 'Saved connections',
                  count: '${_savedConnections.length}',
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: OneUiCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      for (var i = 0; i < _savedConnections.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 68,
                            endIndent: 16,
                            color: rx.border,
                          ),
                        Builder(builder: (context) {
                          final config = _savedConnections[i];
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                            child: Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: rx.accentSoft,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(Icons.dns_outlined,
                                      size: 20, color: rx.accent),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        config.label.isNotEmpty
                                            ? config.label
                                            : config.host,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14.5,
                                          color: rx.textPrimary,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${config.username}@${config.host}:${config.port}',
                                        style: TextStyle(
                                          color: rx.textSecondary,
                                          fontSize: 12,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.delete_outline_rounded,
                                    color: rx.danger,
                                    size: 19,
                                  ),
                                  onPressed: () async {
                                    await CredentialStorage.deleteConnection(
                                        config.id);
                                    _loadSavedConnections();
                                  },
                                ),
                                ElevatedButton(
                                  onPressed: () async {
                                    final res = await ref
                                        .read(sftpProvider.notifier)
                                        .connect(
                                          host: config.host,
                                          port: config.port,
                                          username: config.username,
                                          password: config.password,
                                        );
                                    if (res.success) {
                                      widget.onConnected();
                                    } else if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text(res.message),
                                          backgroundColor: rx.danger,
                                        ),
                                      );
                                    }
                                  },
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 8),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text('Connect',
                                      style: TextStyle(fontSize: 12)),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],

          // Discovered Hosts (below)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                _savedConnections.isNotEmpty ? 20 : 2,
                20,
                10,
              ),
              child: _SftpSectionHeader(
                icon: Icons.lan_outlined,
                title: 'Discovered hosts',
                count: '${discoveryState.hosts.length}',
              ),
            ),
          ),

          if (discoveryState.hosts.isEmpty && !discoveryState.isScanning)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: OneUiCard(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded,
                          size: 36, color: rx.textMuted),
                      const SizedBox(height: 10),
                      Text(
                        'No port 22 SSH hosts detected',
                        style:
                            TextStyle(color: rx.textSecondary, fontSize: 13.5),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () => _showConnectDialog(
                          initialHost: 'homeserver.rexonspace.in',
                          initialLabel: 'Rexon Home Server',
                        ),
                        icon: const Icon(Icons.dns_outlined, size: 17),
                        label: const Text('Connect homeserver.rexonspace.in'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: OneUiCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      for (var i = 0; i < discoveryState.hosts.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            indent: 68,
                            endIndent: 16,
                            color: rx.border,
                          ),
                        Builder(builder: (context) {
                          final host = discoveryState.hosts[i];
                          final pingMs = host.responseMs.toInt();
                          final pingColor = _pingColor(rx, pingMs);
                          final displayName = host.hostname.isNotEmpty
                              ? host.hostname
                              : host.ip;

                          return InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _showConnectDialog(initialHost: host.ip),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 12),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: pingColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Icon(Icons.computer_rounded,
                                        size: 20, color: pingColor),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          displayName,
                                          style: TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w600,
                                            color: rx.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            _HostBadge(
                                              text: 'SSH :22',
                                              color: rx.textSecondary,
                                            ),
                                            const SizedBox(width: 6),
                                            _HostBadge(
                                              text: '${pingMs}ms',
                                              color: pingColor,
                                            ),
                                            if (host.hostname.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  host.ip,
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: rx.textMuted,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  ElevatedButton(
                                    onPressed: () =>
                                        _showConnectDialog(initialHost: host.ip),
                                    style: ElevatedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 8),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text('Connect',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }
}

class _LanPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool accent;
  final VoidCallback? onTap;

  const _LanPill({
    required this.icon,
    required this.label,
    this.accent = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return Material(
      color: rx.surface.withValues(alpha: isDark ? 0.56 : 0.78),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 14, color: accent ? rx.accent : rx.textSecondary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: accent ? rx.accent : rx.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SftpSectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String count;

  const _SftpSectionHeader({
    required this.icon,
    required this.title,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Row(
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
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: rx.card,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            count,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: rx.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _HostBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _HostBadge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
