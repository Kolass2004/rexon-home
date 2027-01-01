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
import 'package:rexon_home/src/features/email/models/email_models.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/email/screens/email_detail_screen.dart';
import 'package:rexon_home/src/features/email/screens/email_inbox_screen.dart';
import 'package:rexon_home/src/features/files/screens/files_hub_screen.dart';
import 'package:rexon_home/src/features/hermes/providers/hermes_provider.dart';
import 'package:rexon_home/src/features/hermes/screens/hermes_chat_screen.dart';
import 'package:rexon_home/src/features/hermes/services/hermes_notification_service.dart';
import 'package:rexon_home/src/features/home/providers/calendar_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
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
  late final PageController _pageController =
      PageController(initialPage: _selectedIndex);
  bool _isAnimatingTab = false;
  String? _sftpPrefillHost;
  String? _sftpPrefillLabel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Warm the full-year Calendar cache quietly once Google scopes are ready.
    ref.listenManual<GoogleAuthState>(googleAuthProvider, (prev, next) {
      if (next.isSignedIn && next.hasScopes && !(prev?.hasScopes ?? false)) {
        unawaited(
          ref.read(calendarProvider.notifier).ensureRangeLoaded(DateTime.now()),
        );
      }
    });
    Future.microtask(() {
      if (!mounted) return;
      ref.read(statusProvider.notifier).setActiveContext(
            foreground: true,
            statusTabActive: _selectedIndex == 2,
          );
      final auth = ref.read(googleAuthProvider);
      if (auth.isSignedIn && auth.hasScopes) {
        unawaited(
          ref.read(calendarProvider.notifier).ensureRangeLoaded(DateTime.now()),
        );
      }
    });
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
        _selectTab(0);
        nav.popUntil((r) => r.isFirst);
        unawaited(nav.push(
          MaterialPageRoute(builder: (_) => const WeatherForecastScreen()),
        ));
      case 'status':
        nav.popUntil((r) => r.isFirst);
        _selectTab(2);
      case 'hermes':
        _selectTab(0);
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
      case 'email_detail':
        _selectTab(0);
        nav.popUntil((r) => r.isFirst);
        final msgId = req.mailId.trim();
        final threadId =
            req.mailThreadId.trim().isNotEmpty ? req.mailThreadId.trim() : msgId;
        if (msgId.isEmpty && threadId.isEmpty) {
          unawaited(nav.push(
            MaterialPageRoute(builder: (_) => const EmailInboxScreen()),
          ));
          break;
        }
        final existing = ref
            .read(emailProvider)
            .messages
            .where((m) =>
                (msgId.isNotEmpty && m.id == msgId) ||
                (threadId.isNotEmpty && m.threadId == threadId))
            .firstOrNull;
        final initialMsg = existing ??
            EmailMessage(
              id: msgId.isNotEmpty ? msgId : threadId,
              threadId: threadId,
              subject: req.mailSubject.trim().isNotEmpty
                  ? req.mailSubject.trim()
                  : '(No subject)',
              from: req.mailFrom.trim(),
              snippet: req.mailSnippet.trim(),
              labelIds: const ['INBOX', 'UNREAD'],
            );
        unawaited(nav.push(
          MaterialPageRoute(
            builder: (_) => EmailDetailScreen(initialMessage: initialMsg),
          ),
        ));
      case 'home':
        nav.popUntil((r) => r.isFirst);
        _selectTab(0);
    }
  }

  void _selectTab(int idx) {
    if (!mounted) return;
    if (_selectedIndex != idx) {
      setState(() => _selectedIndex = idx);
      ref.read(statusProvider.notifier).setActiveContext(
            statusTabActive: idx == 2,
          );
    }
    if (_pageController.hasClients) {
      final currentPage = _pageController.page?.round() ?? _selectedIndex;
      if (currentPage != idx) {
        _isAnimatingTab = true;
        _pageController
            .animateToPage(
              idx,
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() => _isAnimatingTab = false);
      }
    }
  }

  Future<void> _openHermesFromNotification(String sessionId) async {
    if (!mounted) return;
    _selectTab(0);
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
      onSwitchTab: _selectTab,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isForeground = state == AppLifecycleState.resumed;
    ref.read(statusProvider.notifier).setActiveContext(
          foreground: isForeground,
          statusTabActive: _selectedIndex == 2,
        );
    if (isForeground) {
      ref.read(homeProvider.notifier).fetchGoogleData();
      unawaited(
        ref.read(calendarProvider.notifier).ensureRangeLoaded(DateTime.now()),
      );
      ref.read(blogsProvider.notifier).fetchBlogs();
      ref.read(hermesProvider.notifier).fetchCronSessions();
    }
  }

  void _openSftpForHost(String host, String label) {
    setState(() {
      _sftpPrefillHost = host;
      _sftpPrefillLabel = label;
    });
    _selectTab(3); // Files tab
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
      backgroundColor: rx.bg,
      body: PageView(
        controller: _pageController,
        onPageChanged: (idx) {
          if (!_isAnimatingTab && idx != _selectedIndex && mounted) {
            setState(() => _selectedIndex = idx);
            ref.read(statusProvider.notifier).setActiveContext(
                  statusTabActive: idx == 2,
                );
          }
        },
        children: [
          _KeepAlivePage(
            child: HomeScreen(
              onOpenSettings: () => _selectTab(4),
              onOpenBlogs: () => _selectTab(1),
              onOpenStatus: () => _selectTab(2),
            ),
          ),
          const _KeepAlivePage(child: BlogsScreen()),
          _KeepAlivePage(
            child: StatusScreen(onOpenSftpForHost: _openSftpForHost),
          ),
          _KeepAlivePage(
            child: FilesHubScreen(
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
          ),
          const _KeepAlivePage(child: SettingsScreen()),
        ],
      ),
      bottomNavigationBar: _FloatingShellNavBar(
        selectedIndex: _selectedIndex,
        onSelect: _selectTab,
        statusDotColor: statusDotColor,
        activeTransfers: activeTransfers,
        sftpConnected: sftpConnected,
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;

  const _KeepAlivePage({required this.child});

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _FloatingShellNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Color? statusDotColor;
  final int activeTransfers;
  final bool sftpConnected;

  const _FloatingShellNavBar({
    required this.selectedIndex,
    required this.onSelect,
    required this.statusDotColor,
    required this.activeTransfers,
    required this.sftpConnected,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return Container(
      color: rx.bg,
      padding: EdgeInsets.fromLTRB(14, 6, 14, 10 + bottomInset),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: rx.surface.withValues(alpha: isDark ? 0.96 : 0.98),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: rx.border,
            width: isDark ? 0.8 : 0.7,
          ),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.45)
                  : const Color(0x160F172A),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            _ShellNavItem(
              label: 'Brief',
              selected: selectedIndex == 0,
              icon: Icons.auto_awesome_mosaic_outlined,
              selectedIcon: Icons.auto_awesome_mosaic_rounded,
              onTap: () => onSelect(0),
            ),
            _ShellNavItem(
              label: 'Blogs',
              selected: selectedIndex == 1,
              icon: Icons.article_outlined,
              selectedIcon: Icons.article_rounded,
              onTap: () => onSelect(1),
            ),
            _ShellNavItem(
              label: 'Status',
              selected: selectedIndex == 2,
              icon: Icons.monitor_heart_outlined,
              selectedIcon: Icons.monitor_heart_rounded,
              badgeColor: statusDotColor,
              onTap: () => onSelect(2),
            ),
            _ShellNavItem(
              label: 'Files',
              selected: selectedIndex == 3,
              icon: Icons.folder_outlined,
              selectedIcon: Icons.folder_rounded,
              badgeColor: activeTransfers > 0
                  ? rx.accent
                  : (sftpConnected ? rx.success : null),
              badgeText: activeTransfers > 0 ? '$activeTransfers' : null,
              onTap: () => onSelect(3),
            ),
            _ShellNavItem(
              label: 'Settings',
              selected: selectedIndex == 4,
              icon: Icons.tune_rounded,
              selectedIcon: Icons.tune_rounded,
              onTap: () => onSelect(4),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShellNavItem extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData icon;
  final IconData selectedIcon;
  final Color? badgeColor;
  final String? badgeText;
  final VoidCallback onTap;

  const _ShellNavItem({
    required this.label,
    required this.selected,
    required this.icon,
    required this.selectedIcon,
    this.badgeColor,
    this.badgeText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final fg = selected ? rx.textPrimary : rx.textSecondary;

    Widget iconWidget = Icon(selected ? selectedIcon : icon, size: 20, color: fg);
    if (badgeColor != null) {
      iconWidget = Badge(
        backgroundColor: badgeColor,
        label: badgeText != null
            ? Text(
                badgeText!,
                style: const TextStyle(
                  fontSize: 9.5,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              )
            : null,
        smallSize: badgeText != null ? null : 8,
        child: iconWidget,
      );
    }

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? rx.card : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              iconWidget,
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
