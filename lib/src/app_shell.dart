import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/main.dart';
import 'package:rexon_home/src/core/services/home_widget_bridge.dart';
import 'package:rexon_home/src/core/services/share_upload_handler.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';
import 'package:rexon_home/src/features/blogs/screens/blogs_screen.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/cloud/screens/cloud_screen.dart';
import 'package:rexon_home/src/features/cloud/widgets/upload_dialog.dart';
import 'package:rexon_home/src/features/files/screens/files_hub_screen.dart';
import 'package:rexon_home/src/features/hermes/providers/hermes_provider.dart';
import 'package:rexon_home/src/features/hermes/screens/hermes_chat_screen.dart';
import 'package:rexon_home/src/features/hermes/services/hermes_notification_service.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';
import 'package:rexon_home/src/features/home/screens/home_screen.dart';
import 'package:rexon_home/src/features/home/screens/weather_forecast_screen.dart';
import 'package:rexon_home/src/features/settings/screens/settings_screen.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/features/sftp/screens/sftp_tab_screen.dart';
import 'package:rexon_home/src/features/status/providers/status_provider.dart';
import 'package:rexon_home/src/features/status/screens/status_screen.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  String? _sftpPrefillHost;
  String? _sftpPrefillLabel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ShareReceiverBridge.listen((payload) {
      if (mounted) _processShare(payload);
    });
    HermesNotificationService.listenOpenSession((sid) {
      if (mounted) _openHermesFromNotification(sid);
    });
    HomeWidgetBridge.listenRoute((req) {
      if (mounted) _handleWidgetRoute(req);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await ShareReceiverBridge.getInitialShare();
      if (initial != null && mounted) {
        await _processShare(initial);
      }
      final initialHermesSid =
          await HermesNotificationService.getInitialOpenSessionId();
      if (initialHermesSid != null && mounted) {
        await _openHermesFromNotification(initialHermesSid);
      }
      final initialWidgetRoute = await HomeWidgetBridge.getInitialRoute();
      if (initialWidgetRoute != null && mounted) {
        await _handleWidgetRoute(initialWidgetRoute);
      }
    });
  }

  Future<void> _handleWidgetRoute(WidgetRouteRequest req) async {
    if (!mounted) return;
    final nav = rootNavigatorKey.currentState ?? Navigator.of(context);
    switch (req.route) {
      case 'weather':
        setState(() => _selectedIndex = 0);
        nav.popUntil((r) => r.isFirst);
        unawaited(nav.push(
          MaterialPageRoute(builder: (_) => const WeatherForecastScreen()),
        ));
      case 'status':
        nav.popUntil((r) => r.isFirst);
        setState(() => _selectedIndex = 2);
      case 'hermes':
        setState(() => _selectedIndex = 0);
        if (req.newChat) {
          await ref.read(hermesProvider.notifier).newSession();
        } else if (req.sessionId.isNotEmpty) {
          await ref
              .read(hermesProvider.notifier)
              .openOrFetchSession(req.sessionId);
        }
        if (!mounted) return;
        if (!HermesChatScreen.isRouteOpen) {
          unawaited(nav.push(
            MaterialPageRoute(builder: (_) => const HermesChatScreen()),
          ));
        }
      case 'home':
        nav.popUntil((r) => r.isFirst);
        setState(() => _selectedIndex = 0);
    }
  }

  Future<void> _openHermesFromNotification(String sessionId) async {
    if (!mounted) return;
    setState(() => _selectedIndex = 0);
    if (sessionId.isNotEmpty) {
      await ref.read(hermesProvider.notifier).openOrFetchSession(sessionId);
    }
    if (!mounted) return;
    if (!HermesChatScreen.isRouteOpen) {
      final nav = rootNavigatorKey.currentState ?? Navigator.of(context);
      unawaited(nav.push(
        MaterialPageRoute(builder: (_) => const HermesChatScreen()),
      ));
    }
  }

  Future<void> _processShare(SharePayload payload) async {
    await handleIncomingSharePayload(
      context: context,
      ref: ref,
      payload: payload,
      onSwitchTab: (idx) {
        if (mounted) setState(() => _selectedIndex = idx);
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(homeProvider.notifier).fetchGoogleData();
      ref.read(blogsProvider.notifier).fetchBlogs();
      ref.read(hermesProvider.notifier).fetchCronSessions();
    }
  }

  void _openSftpForHost(String host, String label) {
    setState(() {
      _sftpPrefillHost = host;
      _sftpPrefillLabel = label;
      _selectedIndex = 3; // Files tab
    });
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SftpTabScreen(
          prefillHost: host,
          prefillLabel: label,
          onPrefillConsumed: () {
            if (mounted && _sftpPrefillHost != null) {
              setState(() {
                _sftpPrefillHost = null;
                _sftpPrefillLabel = null;
              });
            }
          },
          onUploadLocalToCloud: _uploadLocalNodeToCloud,
        ),
      ),
    );
  }

  Future<void> _uploadLocalNodeToCloud(FileNode node) async {
    final cloudState = ref.read(cloudProvider);
    if (!cloudState.isAuthenticated) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Sign in to Rexon Cloud first to upload files.')),
        );
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CloudScreen()),
        );
      }
      return;
    }
    await showCloudUploadDialog(
      context,
      ref,
      initialFile: File(node.path),
      initialFilename: node.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusData = ref.watch(statusProvider.select((s) => s.data));
    final statusError = ref.watch(statusProvider.select((s) => s.error));
    final sftpConnected = ref.watch(
      sftpProvider.select((s) => s.status == ConnectionStatus.connected),
    );
    final activeTransfers =
        ref.watch(transferProvider.select((t) => t.activeCount));

    final rx = context.rx;
    Color? statusDotColor;
    if (statusError != null) {
      statusDotColor = rx.danger;
    } else if (statusData != null) {
      statusDotColor = statusData.offlineCount == 0
          ? rx.success
          : statusData.offlineCount == statusData.serviceCount
              ? rx.danger
              : rx.warning;
    }

    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          HomeScreen(
            onOpenSettings: () => setState(() => _selectedIndex = 4),
          ),
          const BlogsScreen(),
          StatusScreen(onOpenSftpForHost: _openSftpForHost),
          FilesHubScreen(
            sftpPrefillHost: _sftpPrefillHost,
            sftpPrefillLabel: _sftpPrefillLabel,
            onPrefillConsumed: () {
              if (_sftpPrefillHost != null) {
                setState(() {
                  _sftpPrefillHost = null;
                  _sftpPrefillLabel = null;
                });
              }
            },
            onUploadLocalToCloud: _uploadLocalNodeToCloud,
          ),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: rx.surface,
          border: Border(top: BorderSide(color: rx.border, width: 0.8)),
        ),
        child: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.auto_awesome_mosaic_outlined),
              selectedIcon: Icon(Icons.auto_awesome_mosaic_rounded),
              label: 'Brief',
            ),
            const NavigationDestination(
              icon: Icon(Icons.article_outlined),
              selectedIcon: Icon(Icons.article_rounded),
              label: 'Blogs',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: statusDotColor != null,
                backgroundColor: statusDotColor ?? rx.textMuted,
                smallSize: 8,
                child: const Icon(Icons.monitor_heart_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: statusDotColor != null,
                backgroundColor: statusDotColor ?? rx.textMuted,
                smallSize: 8,
                child: const Icon(Icons.monitor_heart_rounded),
              ),
              label: 'Status',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: activeTransfers > 0 || sftpConnected,
                backgroundColor: activeTransfers > 0 ? rx.accent : rx.success,
                label: activeTransfers > 0
                    ? Text('$activeTransfers',
                        style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.bold))
                    : null,
                smallSize: activeTransfers > 0 ? null : 8,
                child: const Icon(Icons.folder_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: activeTransfers > 0 || sftpConnected,
                backgroundColor: activeTransfers > 0 ? rx.accent : rx.success,
                label: activeTransfers > 0
                    ? Text('$activeTransfers',
                        style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.bold))
                    : null,
                smallSize: activeTransfers > 0 ? null : 8,
                child: const Icon(Icons.folder_rounded),
              ),
              label: 'Files',
            ),
            const NavigationDestination(
              icon: Icon(Icons.tune_rounded),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
