import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/main.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/authenticator/providers/totp_provider.dart';
import 'package:rexon_home/src/features/authenticator/screens/totp_home_screen.dart';
import 'package:rexon_home/src/features/cloud/models/cloud_models.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/cloud/widgets/api_keys_sheet.dart';
import 'package:rexon_home/src/features/hermes/providers/hermes_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _cameraGranted = false;
  bool _storageGranted = false;
  bool _locationGranted = false;
  bool _notificationsGranted = false;
  DateTime? _lastBgSync;
  bool _syncingNow = false;

  @override
  void initState() {
    super.initState();
    _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final camera = await Permission.camera.isGranted;
    final storage = await Permission.storage.isGranted;
    final manage = await Permission.manageExternalStorage.isGranted;
    final loc = await Permission.locationWhenInUse.isGranted;
    final notif = await Permission.notification.isGranted;
    final syncStatus = await BackgroundSyncService.getStatus();
    if (mounted) {
      setState(() {
        _cameraGranted = camera;
        _storageGranted = storage || manage;
        _locationGranted = loc;
        _notificationsGranted = notif;
        _lastBgSync = syncStatus.lastSync;
      });
    }
  }

  Future<void> _requestCamera() async {
    await Permission.camera.request();
    await _refreshPermissions();
  }

  Future<void> _requestStorage() async {
    var status = await Permission.storage.request();
    if (!status.isGranted) {
      status = await Permission.manageExternalStorage.request();
    }
    await _refreshPermissions();
    if (status.isGranted) {
      ref.read(localStorageProvider.notifier).initLocalDirectory();
    }
  }

  Future<void> _requestLocation() async {
    await Permission.locationWhenInUse.request();
    await _refreshPermissions();
  }

  Future<void> _requestNotifications() async {
    await BackgroundSyncService.requestNotificationPermission();
    await _refreshPermissions();
  }

  Future<void> _triggerBgSyncNow() async {
    setState(() => _syncingNow = true);
    await BackgroundSyncService.syncNow();
    await _refreshPermissions();
    if (mounted) setState(() => _syncingNow = false);
  }

  Future<void> _runFirebaseSync(BuildContext context) async {
    await CredentialStorage.syncWithFirebase();
    await ref.read(hermesProvider.notifier).syncAllHistory();
    await ref.read(totpProvider.notifier).unlockAndSync();
    if (context.mounted) {
      final fbErr = FirebaseSyncService.status.lastError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            fbErr == null
                ? 'Firebase sync completed'
                : 'Firebase sync: $fbErr',
          ),
        ),
      );
    }
  }

  String _pollIntervalLabel(int seconds) =>
      seconds <= 0 ? 'Off' : 'Every ${seconds}s';

  void _openGoogleAccountPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _GoogleAccountSettingsPage(
          onRunFirebaseSync: _runFirebaseSync,
        ),
      ),
    );
  }

  void _openCloudAccountSheet() {
    final rx = context.rx;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _CloudAccountSheet(
        onRunFirebaseSync: _runFirebaseSync,
      ),
    );
  }

  void _openEndpointsPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const _EndpointsSettingsPage(),
      ),
    );
  }

  Future<void> _showPollingIntervalSheet(int currentSeconds) async {
    final rx = context.rx;
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: rx.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: rx.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Status Polling Interval',
                style: AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'How often live server telemetry refreshes on the Status tab.',
                style: TextStyle(fontSize: 12.5, color: rx.textMuted),
              ),
              const SizedBox(height: 14),
              for (final opt in const [
                (label: 'Every 2 seconds (Fast)', sec: 2),
                (label: 'Every 5 seconds (Default)', sec: 5),
                (label: 'Every 10 seconds', sec: 10),
                (label: 'Every 30 seconds', sec: 30),
                (label: 'Manual refresh only (Off)', sec: 0),
              ]) ...[
                Material(
                  color: currentSeconds == opt.sec ? rx.accentSoft : rx.card,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(ctx).pop(opt.sec),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              opt.label,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: currentSeconds == opt.sec
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: currentSeconds == opt.sec
                                    ? rx.accent
                                    : rx.textPrimary,
                              ),
                            ),
                          ),
                          if (currentSeconds == opt.sec)
                            Icon(Icons.check_rounded, color: rx.accent, size: 20),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      await ref.read(settingsProvider.notifier).setStatusPollSeconds(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final cloudState = ref.watch(cloudProvider);
    final googleAuth = ref.watch(googleAuthProvider);
    final totpState = ref.watch(totpProvider);
    final rx = context.rx;
    final grantedPermissions = [
      _cameraGranted,
      _storageGranted,
      _locationGranted,
      _notificationsGranted,
    ].where((g) => g).length;

    return Scaffold(
      backgroundColor: rx.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refreshPermissions,
          color: rx.accent,
          backgroundColor: rx.surface,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Spacious One UI Editorial Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Settings',
                          style: AppTheme.headerStyle(
                            fontSize: 29,
                            color: rx.textPrimary,
                            letterSpacing: -0.65,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 36),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    // ── Profile Card (One UI Account Header) ─────────────────
                    _AccountHeroCard(
                      auth: googleAuth,
                      onTap: _openGoogleAccountPage,
                    ),

                    const SizedBox(height: 22),

                    // ── Category 1: Accounts & Security ──────────────────────
                    const _CategoryLabel(text: 'Accounts & Security'),
                    const SizedBox(height: 8),
                    OneUiCard(
                      child: Column(
                        children: [
                          _SettingsNavTile(
                            icon: Icons.account_circle_outlined,
                            iconBg: const Color(0xFF3E7BFA),
                            title: 'Google Account & Firebase',
                            subtitle: googleAuth.isSignedIn
                                ? (googleAuth.hasScopes
                                    ? 'Calendar, Mail & cloud backup active'
                                    : 'Tap to grant Calendar & Mail access')
                                : 'Sign in for Google & Firebase sync',
                            badgeText: googleAuth.isSignedIn
                                ? (googleAuth.hasScopes ? 'Active' : 'Action')
                                : 'Offline',
                            badgeColor: googleAuth.isSignedIn
                                ? (googleAuth.hasScopes
                                    ? rx.success
                                    : rx.warning)
                                : rx.textMuted,
                            onTap: _openGoogleAccountPage,
                          ),
                          _InsetDivider(),
                          _SettingsNavTile(
                            icon: Icons.cloud_queue_rounded,
                            iconBg: const Color(0xFF06B6D4),
                            title: 'Rexon Cloud R2',
                            subtitle: cloudState.isAuthenticated
                                ? (cloudState.user?.email ??
                                    'API key session (/api/v1/*)')
                                : 'Not connected',
                            badgeText: cloudState.isAuthenticated
                                ? (cloudState.authMode == CloudAuthMode.apiKey
                                    ? 'API Key'
                                    : 'Connected')
                                : 'Offline',
                            badgeColor: cloudState.isAuthenticated
                                ? rx.success
                                : rx.textMuted,
                            onTap: _openCloudAccountSheet,
                          ),
                          _InsetDivider(),
                          _SettingsNavTile(
                            icon: Icons.verified_user_outlined,
                            iconBg: const Color(0xFF10B981),
                            title: 'Rexon Authenticator',
                            subtitle: totpState.encryptedCount > 0
                                ? '${totpState.encryptedCount} encrypted TOTP key${totpState.encryptedCount == 1 ? '' : 's'}'
                                : 'Protected with device lock',
                            badgeText: 'Locked',
                            badgeColor: rx.accent,
                            onTap: () =>
                                TotpHomeScreen.authenticateAndOpen(context),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),

                    // ── Category 2: Appearance ───────────────────────────────
                    const _CategoryLabel(text: 'Appearance'),
                    const SizedBox(height: 8),
                    OneUiCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _IconBadge(
                                icon: context.isDark
                                    ? Icons.dark_mode_rounded
                                    : Icons.light_mode_rounded,
                                color: const Color(0xFF8B5CF6),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'App theme',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: rx.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      'Light, Dark, or match system theme',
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
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: rx.card,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: rx.border),
                            ),
                            child: Row(
                              children: [
                                for (final opt in const [
                                  (
                                    label: 'System',
                                    mode: ThemeMode.system,
                                    icon: Icons.brightness_auto_rounded
                                  ),
                                  (
                                    label: 'Light',
                                    mode: ThemeMode.light,
                                    icon: Icons.light_mode_rounded
                                  ),
                                  (
                                    label: 'Dark',
                                    mode: ThemeMode.dark,
                                    icon: Icons.dark_mode_rounded
                                  ),
                                ])
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () => ref
                                          .read(settingsProvider.notifier)
                                          .setThemeMode(opt.mode),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 180),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: settings.themeMode == opt.mode
                                              ? rx.accent
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              opt.icon,
                                              size: 15,
                                              color:
                                                  settings.themeMode == opt.mode
                                                      ? rx.onAccent
                                                      : rx.textSecondary,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              opt.label,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: settings.themeMode ==
                                                        opt.mode
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: settings.themeMode ==
                                                        opt.mode
                                                    ? rx.onAccent
                                                    : rx.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),

                    // ── Category 3: Sync & Servers ───────────────────────────
                    const _CategoryLabel(text: 'Sync & Servers'),
                    const SizedBox(height: 8),
                    OneUiCard(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                            child: Row(
                              children: [
                                const _IconBadge(
                                  icon: Icons.sync_rounded,
                                  color: Color(0xFF3B82F6),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Background auto sync',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14.5,
                                          color: rx.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        settings.bgSyncEnabled
                                            ? (_lastBgSync != null
                                                ? 'Every 1 min · Last at ${DateFormat('HH:mm').format(_lastBgSync!)}'
                                                : 'Every 1 min · Pending first sync')
                                            : 'Disabled · Pull down to refresh manually',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: rx.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch.adaptive(
                                  value: settings.bgSyncEnabled,
                                  activeTrackColor: rx.accent,
                                  onChanged: (next) async {
                                    if (next) {
                                      await BackgroundSyncService
                                          .requestNotificationPermission();
                                    }
                                    await ref
                                        .read(settingsProvider.notifier)
                                        .setBgSyncEnabled(next);
                                    await _refreshPermissions();
                                  },
                                ),
                              ],
                            ),
                          ),
                          if (settings.bgSyncEnabled) ...[
                            _InsetDivider(),
                            _SettingsNavTile(
                              icon: Icons.bolt_rounded,
                              iconBg: const Color(0xFF0EA5E9),
                              title: _syncingNow
                                  ? 'Running background sync...'
                                  : 'Run background sync now',
                              subtitle: 'Updates events, inbox & new blogs',
                              trailingWidget: _syncingNow
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: rx.accent,
                                      ),
                                    )
                                  : null,
                              onTap: _syncingNow ? () {} : _triggerBgSyncNow,
                            ),
                          ],
                          _InsetDivider(),
                          _SettingsNavTile(
                            icon: Icons.speed_rounded,
                            iconBg: const Color(0xFFF59E0B),
                            title: 'Status polling interval',
                            subtitle: 'Auto-refresh rate on Status screen',
                            badgeText:
                                _pollIntervalLabel(settings.statusPollSeconds),
                            badgeColor: settings.statusPollSeconds > 0
                                ? rx.accent
                                : rx.textMuted,
                            onTap: () => _showPollingIntervalSheet(
                              settings.statusPollSeconds,
                            ),
                          ),
                          _InsetDivider(),
                          _SettingsNavTile(
                            icon: Icons.dns_outlined,
                            iconBg: const Color(0xFF6366F1),
                            title: 'Server endpoints & API tokens',
                            subtitle: 'Status API, Cloud R2 & Hermes Agent',
                            onTap: _openEndpointsPage,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),

                    // ── Category 4: Permissions ──────────────────────────────
                    _CategoryLabel(
                      text: 'Permissions',
                      trailing: '$grantedPermissions of 4 granted',
                    ),
                    const SizedBox(height: 8),
                    OneUiCard(
                      child: Column(
                        children: [
                          _PermissionRow(
                            icon: Icons.qr_code_scanner_rounded,
                            iconColor: const Color(0xFF10B981),
                            title: 'Camera access',
                            subtitle: _cameraGranted
                                ? 'Ready for QR 2FA scanning'
                                : 'Needed to scan authenticator QR codes',
                            granted: _cameraGranted,
                            onGrant: _requestCamera,
                          ),
                          _InsetDivider(),
                          _PermissionRow(
                            icon: Icons.sd_card_outlined,
                            iconColor: const Color(0xFF3E7BFA),
                            title: 'Storage access',
                            subtitle: _storageGranted
                                ? 'Ready for SFTP & downloads'
                                : 'Needed for SFTP file transfers',
                            granted: _storageGranted,
                            onGrant: _requestStorage,
                          ),
                          _InsetDivider(),
                          _PermissionRow(
                            icon: Icons.wifi_find_rounded,
                            iconColor: const Color(0xFF8B5CF6),
                            title: 'LAN discovery',
                            subtitle: _locationGranted
                                ? 'Wi-Fi subnet scan active'
                                : 'Optional for local SFTP discovery',
                            granted: _locationGranted,
                            onGrant: _requestLocation,
                          ),
                          _InsetDivider(),
                          _PermissionRow(
                            icon: Icons.notifications_active_outlined,
                            iconColor: const Color(0xFFF59E0B),
                            title: 'Notifications',
                            subtitle: _notificationsGranted
                                ? 'Event, mail, blog & Hermes alerts active'
                                : 'Needed for background alerts',
                            granted: _notificationsGranted,
                            onGrant: _requestNotifications,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 22),

                    // ── Category 5: Setup & System ───────────────────────────
                    const _CategoryLabel(text: 'Setup'),
                    const SizedBox(height: 8),
                    OneUiCard(
                      child: _SettingsNavTile(
                        icon: Icons.auto_fix_high_rounded,
                        iconBg: const Color(0xFFEC4899),
                        title: 'Open Setup Wizard',
                        subtitle: 'Re-run initial Google, Cloud & SFTP onboarding',
                        onTap: () async {
                          ref
                              .read(skipAutoOnboardingBypassProvider.notifier)
                              .state = true;
                          await ref
                              .read(settingsProvider.notifier)
                              .setOnboardingCompleted(false);
                          rootNavigatorKey.currentState
                              ?.popUntil((route) => route.isFirst);
                        },
                      ),
                    ),
                  ]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryLabel extends StatelessWidget {
  final String text;
  final String? trailing;

  const _CategoryLabel({required this.text, this.trailing});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          Text(
            text,
            style: AppTheme.headerStyle(
              fontSize: 13.5,
              color: rx.accent,
            ),
          ),
          const Spacer(),
          if (trailing != null)
            Text(
              trailing!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: rx.textMuted,
              ),
            ),
        ],
      ),
    );
  }
}

class _InsetDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 0.6,
      indent: 68,
      endIndent: 16,
      color: context.rx.border.withValues(alpha: 0.7),
    );
  }
}

class _IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _IconBadge({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, size: 19, color: color),
    );
  }
}

class _GoogleAvatar extends StatefulWidget {
  final GoogleAuthState auth;
  final double size;

  const _GoogleAvatar({required this.auth, required this.size});

  @override
  State<_GoogleAvatar> createState() => _GoogleAvatarState();
}

class _GoogleAvatarState extends State<_GoogleAvatar> {
  File? _cachedFile;
  String? _activeUrl;

  @override
  void initState() {
    super.initState();
    _resolvePhoto();
  }

  @override
  void didUpdateWidget(_GoogleAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth.effectivePhotoUrl != widget.auth.effectivePhotoUrl) {
      _resolvePhoto();
    }
  }

  Future<void> _resolvePhoto() async {
    final url = widget.auth.effectivePhotoUrl;
    if (url == null || url.isEmpty) {
      if (_cachedFile != null || _activeUrl != null) {
        setState(() {
          _cachedFile = null;
          _activeUrl = null;
        });
      }
      return;
    }

    _activeUrl = url;
    final mem = ImageCacheService.getMemoryCached(url);
    if (mem != null && mem.existsSync()) {
      setState(() => _cachedFile = mem);
      return;
    }

    final fetched = await ImageCacheService.getOrFetch(url);
    if (!mounted || _activeUrl != url) return;
    if (fetched != null) {
      setState(() => _cachedFile = fetched);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final auth = widget.auth;
    final size = widget.size;
    final initial = auth.isSignedIn
        ? ((auth.effectiveDisplayName?.isNotEmpty == true
                ? auth.effectiveDisplayName![0]
                : (auth.effectiveEmail.isNotEmpty
                    ? auth.effectiveEmail[0]
                    : 'G'))
            .toUpperCase())
        : null;

    if (_cachedFile != null) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: rx.border, width: 0.8),
        ),
        child: ClipOval(
          child: Image.file(
            _cachedFile!,
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: auth.isSignedIn ? rx.accentSoft : rx.card,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: initial != null
          ? Text(
              initial,
              style: AppTheme.headerStyle(fontSize: size * 0.4, color: rx.accent),
            )
          : Icon(
              Icons.person_outline_rounded,
              size: size * 0.48,
              color: rx.textSecondary,
            ),
    );
  }
}

class _AccountHeroCard extends StatelessWidget {
  final GoogleAuthState auth;
  final VoidCallback onTap;

  const _AccountHeroCard({required this.auth, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;

    return OneUiCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
      child: Row(
        children: [
          _GoogleAvatar(auth: auth, size: 50),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  auth.isSignedIn
                      ? (auth.effectiveDisplayName ?? 'Google Account')
                      : 'Sign in with Google',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.headerStyle(
                    fontSize: 16.5,
                    color: rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  auth.isSignedIn
                      ? auth.effectiveEmail
                      : 'Sync Calendar, Inbox & encrypted Firebase backups',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: rx.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: rx.textMuted, size: 22),
        ],
      ),
    );
  }
}

class _SettingsNavTile extends StatelessWidget {
  final IconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final String? badgeText;
  final Color? badgeColor;
  final Widget? trailingWidget;
  final VoidCallback onTap;

  const _SettingsNavTile({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.subtitle,
    this.badgeText,
    this.badgeColor,
    this.trailingWidget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _IconBadge(icon: icon, color: iconBg),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                        color: rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: rx.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (trailingWidget != null)
                trailingWidget!
              else ...[
                if (badgeText != null) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (badgeColor ?? rx.textMuted).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      badgeText!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeColor ?? rx.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                ],
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: rx.textMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final bool granted;
  final VoidCallback onGrant;

  const _PermissionRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onGrant,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          _IconBadge(
            icon: icon,
            color: granted ? rx.success : iconColor,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                    color: rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: rx.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          granted
              ? Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: rx.success.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Granted',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: rx.success,
                    ),
                  ),
                )
              : OutlinedButton(
                  onPressed: onGrant,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                  ),
                  child: const Text('Allow', style: TextStyle(fontSize: 12)),
                ),
        ],
      ),
    );
  }
}

class _GoogleAccountSettingsPage extends ConsumerWidget {
  final Future<void> Function(BuildContext context) onRunFirebaseSync;

  const _GoogleAccountSettingsPage({required this.onRunFirebaseSync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final googleAuth = ref.watch(googleAuthProvider);
    final rx = context.rx;

    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        titleSpacing: 6,
        title: Text(
          'Google & Firebase',
          style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          OneUiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (googleAuth.isSignedIn) ...[
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        _GoogleAvatar(auth: googleAuth, size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                googleAuth.effectiveDisplayName ??
                                    'Google Account',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                  color: rx.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                googleAuth.effectiveEmail,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: rx.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: googleAuth.isFirebaseLinked
                                ? rx.success
                                : rx.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            googleAuth.isFirebaseLinked
                                ? 'Firebase sync active (Hermes, SFTP & Authenticator)'
                                : 'Sign in again once to link Firebase backup',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: rx.textSecondary,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => onRunFirebaseSync(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                          ),
                          child: const Text('Sync now',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Row(
                      children: [
                        if (!googleAuth.hasScopes) ...[
                          Expanded(
                            child: FilledButton(
                              onPressed: googleAuth.isBusy
                                  ? null
                                  : () => ref
                                      .read(googleAuthProvider.notifier)
                                      .authorizeCalendarAndMail(),
                              child: const Text('Grant Access'),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: googleAuth.isBusy
                                ? null
                                : () => _confirmSignOut(
                                      context,
                                      ref,
                                      googleAuth,
                                    ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: rx.danger,
                              side: BorderSide(
                                color: rx.danger.withValues(alpha: 0.4),
                              ),
                            ),
                            icon: const Icon(Icons.logout_rounded, size: 16),
                            label: const Text('Sign out'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Sign in with Google to sync today’s Calendar, Inbox alerts, Hermes history, SFTP profiles, and encrypted TOTP keys.',
                          style: TextStyle(
                            fontSize: 13,
                            color: rx.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: googleAuth.isBusy
                              ? null
                              : () => ref
                                  .read(googleAuthProvider.notifier)
                                  .signIn(),
                          icon: googleAuth.isBusy
                              ? SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: rx.onAccent,
                                  ),
                                )
                              : const Icon(Icons.login_rounded, size: 17),
                          label: Text(
                            googleAuth.isBusy
                                ? 'Signing in...'
                                : 'Sign in with Google',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (googleAuth.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      googleAuth.error!,
                      style: TextStyle(fontSize: 12, color: rx.danger),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    WidgetRef ref,
    GoogleAuthState googleAuth,
  ) async {
    final rx = context.rx;
    final emailLabel = googleAuth.effectiveEmail.isNotEmpty
        ? googleAuth.effectiveEmail
        : 'your Google account';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out of Google?'),
        content: Text(
          'You will be signed out of $emailLabel and Rexon Cloud, and returned to the welcome screen. Your data stays backed up in Firestore.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: rx.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    ref.read(skipAutoOnboardingBypassProvider.notifier).state = false;
    rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    await ref.read(settingsProvider.notifier).setOnboardingCompleted(false);
    await Future.wait([
      ref.read(cloudProvider.notifier).signOut(),
      ref.read(googleAuthProvider.notifier).signOut(),
    ]);
  }
}

class _CloudAccountSheet extends ConsumerWidget {
  final Future<void> Function(BuildContext context) onRunFirebaseSync;

  const _CloudAccountSheet({required this.onRunFirebaseSync});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloudState = ref.watch(cloudProvider);
    final googleAuth = ref.watch(googleAuthProvider);
    final rx = context.rx;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: rx.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Rexon Cloud R2',
              style: AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: rx.card,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  _IconBadge(
                    icon: cloudState.isAuthenticated
                        ? Icons.verified_user_outlined
                        : Icons.person_off_outlined,
                    color: cloudState.isAuthenticated
                        ? rx.success
                        : rx.textMuted,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cloudState.user?.name ??
                              (cloudState.authMode == CloudAuthMode.apiKey
                                  ? 'API Key Session'
                                  : 'Not signed in'),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: rx.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cloudState.user?.email ??
                              (cloudState.authMode == CloudAuthMode.apiKey
                                  ? 'Authenticated via /api/v1/*'
                                  : 'Open Files -> Cloud to connect'),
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
            if (cloudState.isAuthenticated) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (cloudState.authMode == CloudAuthMode.session) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => const ApiKeysSheet(),
                          );
                        },
                        icon: const Icon(Icons.vpn_key_outlined, size: 16),
                        label: const Text('API Keys'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ] else if (googleAuth.isFirebaseLinked) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          Navigator.of(context).pop();
                          await onRunFirebaseSync(context);
                        },
                        icon: const Icon(Icons.sync_rounded, size: 16),
                        label: const Text('Sync Firebase'),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await ref.read(cloudProvider.notifier).signOut();
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: rx.danger,
                        side: BorderSide(
                          color: rx.danger.withValues(alpha: 0.4),
                        ),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('Sign out'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EndpointsSettingsPage extends ConsumerStatefulWidget {
  const _EndpointsSettingsPage();

  @override
  ConsumerState<_EndpointsSettingsPage> createState() =>
      _EndpointsSettingsPageState();
}

class _EndpointsSettingsPageState extends ConsumerState<_EndpointsSettingsPage> {
  late TextEditingController _statusUrlCtrl;
  late TextEditingController _cloudUrlCtrl;
  late TextEditingController _hermesUrlCtrl;
  late TextEditingController _hermesApiKeyCtrl;
  bool _obscureHermesKey = true;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _statusUrlCtrl = TextEditingController(text: settings.statusBaseUrl);
    _cloudUrlCtrl = TextEditingController(text: settings.cloudBaseUrl);
    _hermesUrlCtrl = TextEditingController(text: settings.hermesBaseUrl);
    _hermesApiKeyCtrl = TextEditingController(text: settings.hermesApiKey);
  }

  @override
  void dispose() {
    _statusUrlCtrl.dispose();
    _cloudUrlCtrl.dispose();
    _hermesUrlCtrl.dispose();
    _hermesApiKeyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        titleSpacing: 6,
        title: Text(
          'Server Endpoints',
          style: AppTheme.headerStyle(fontSize: 20, color: rx.textPrimary),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          const _CategoryLabel(text: 'API Base URLs'),
          const SizedBox(height: 8),
          OneUiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _statusUrlCtrl,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'API Status URL',
                    prefixIcon: Icon(Icons.monitor_heart_outlined, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _cloudUrlCtrl,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Rexon Cloud R2 URL',
                    prefixIcon: Icon(Icons.cloud_outlined, size: 18),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _CategoryLabel(text: 'Hermes Agent'),
          const SizedBox(height: 8),
          OneUiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _hermesUrlCtrl,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Hermes Agent API URL',
                    prefixIcon: Icon(Icons.auto_awesome_outlined, size: 18),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _hermesApiKeyCtrl,
                  obscureText: _obscureHermesKey,
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Hermes Bearer Token',
                    prefixIcon: const Icon(Icons.key_outlined, size: 18),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureHermesKey
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () => setState(
                        () => _obscureHermesKey = !_obscureHermesKey,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () async {
                    await ref.read(settingsProvider.notifier).resetDefaults();
                    final defaults = ref.read(settingsProvider);
                    _statusUrlCtrl.text = defaults.statusBaseUrl;
                    _cloudUrlCtrl.text = defaults.cloudBaseUrl;
                    _hermesUrlCtrl.text = defaults.hermesBaseUrl;
                    _hermesApiKeyCtrl.text = defaults.hermesApiKey;
                    ref.read(hermesProvider.notifier).refreshModels();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Reset to defaults')),
                      );
                    }
                  },
                  child: const Text('Reset Defaults'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () async {
                    await ref.read(settingsProvider.notifier).updateUrls(
                          statusBaseUrl: _statusUrlCtrl.text,
                          cloudBaseUrl: _cloudUrlCtrl.text,
                          hermesBaseUrl: _hermesUrlCtrl.text,
                          hermesApiKey: _hermesApiKeyCtrl.text,
                        );
                    ref.read(hermesProvider.notifier).refreshModels();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Endpoints saved')),
                      );
                      Navigator.of(context).pop();
                    }
                  },
                  child: const Text('Save Endpoints'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
