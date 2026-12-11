import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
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
  late TextEditingController _statusUrlCtrl;
  late TextEditingController _cloudUrlCtrl;
  late TextEditingController _hermesUrlCtrl;
  late TextEditingController _hermesApiKeyCtrl;
  bool _obscureHermesKey = true;
  bool _storageGranted = false;
  bool _locationGranted = false;
  bool _notificationsGranted = false;
  DateTime? _lastBgSync;
  bool _syncingNow = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _statusUrlCtrl = TextEditingController(text: settings.statusBaseUrl);
    _cloudUrlCtrl = TextEditingController(text: settings.cloudBaseUrl);
    _hermesUrlCtrl = TextEditingController(text: settings.hermesBaseUrl);
    _hermesApiKeyCtrl = TextEditingController(text: settings.hermesApiKey);
    _refreshPermissions();
  }

  @override
  void dispose() {
    _statusUrlCtrl.dispose();
    _cloudUrlCtrl.dispose();
    _hermesUrlCtrl.dispose();
    _hermesApiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshPermissions() async {
    final storage = await Permission.storage.isGranted;
    final manage = await Permission.manageExternalStorage.isGranted;
    final loc = await Permission.locationWhenInUse.isGranted;
    final notif = await Permission.notification.isGranted;
    final syncStatus = await BackgroundSyncService.getStatus();
    if (mounted) {
      setState(() {
        _storageGranted = storage || manage;
        _locationGranted = loc;
        _notificationsGranted = notif;
        _lastBgSync = syncStatus.lastSync;
      });
    }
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

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final cloudState = ref.watch(cloudProvider);
    final googleAuth = ref.watch(googleAuthProvider);
    final rx = context.rx;
    final bgActive = settings.bgSyncEnabled;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Text(
          'Settings',
          style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh status',
            icon: Icon(Icons.refresh_rounded, color: rx.textPrimary),
            onPressed: _refreshPermissions,
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // ── Appearance / Light & Dark Theme Switcher ─────────────────
          const _SectionTitle(
            icon: Icons.palette_outlined,
            text: 'Appearance',
          ),
          const SizedBox(height: 8),
          OneUiCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'App theme',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Switch between Light, Dark, or follow system',
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      context.isDark
                          ? Icons.dark_mode_rounded
                          : Icons.light_mode_rounded,
                      color: rx.accent,
                      size: 20,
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
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: settings.themeMode == opt.mode
                                    ? rx.accent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    opt.icon,
                                    size: 15,
                                    color: settings.themeMode == opt.mode
                                        ? rx.onAccent
                                        : rx.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    opt.label,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: settings.themeMode == opt.mode
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: settings.themeMode == opt.mode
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

          const SizedBox(height: 20),

          // ── Google Account ──────────────────────────────────────────────
          _SectionTitle(
            icon: Icons.account_circle_outlined,
            text: 'Google account',
            trailing: googleAuth.isSignedIn
                ? (googleAuth.hasScopes ? 'Synced' : 'Needs access')
                : 'Offline',
            trailingColor: googleAuth.isSignedIn
                ? (googleAuth.hasScopes ? rx.success : rx.warning)
                : rx.textMuted,
          ),
          const SizedBox(height: 8),
          OneUiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (googleAuth.isSignedIn) ...[
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: rx.accentSoft,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (googleAuth.effectiveDisplayName?.isNotEmpty == true
                                    ? googleAuth.effectiveDisplayName![0]
                                    : (googleAuth.effectiveEmail.isNotEmpty
                                        ? googleAuth.effectiveEmail[0]
                                        : 'G'))
                                .toUpperCase(),
                            style: AppTheme.headerStyle(
                              fontSize: 18,
                              color: rx.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                googleAuth.effectiveDisplayName ??
                                    'Google Account',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: rx.textPrimary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                googleAuth.effectiveEmail,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rx.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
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
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: googleAuth.isFirebaseLinked
                                ? rx.success
                                : rx.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            googleAuth.isFirebaseLinked
                                ? 'Firebase sync: Hermes & SFTP active'
                                : 'Re-sign in once to link Firebase sync',
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textSecondary,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => _runFirebaseSync(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                          ),
                          child: const Text('Sync',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Row(
                      children: [
                        if (!googleAuth.hasScopes) ...[
                          Expanded(
                            child: ElevatedButton(
                              onPressed: googleAuth.isBusy
                                  ? null
                                  : () => ref
                                      .read(googleAuthProvider.notifier)
                                      .authorizeCalendarAndMail(),
                              child: const Text('Grant Access',
                                  style: TextStyle(fontSize: 13)),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: googleAuth.isBusy
                                ? null
                                : () => ref
                                    .read(googleAuthProvider.notifier)
                                    .signOut(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: rx.danger,
                              side: BorderSide(
                                  color: rx.danger.withValues(alpha: 0.4)),
                            ),
                            icon: const Icon(Icons.logout_rounded, size: 16),
                            label: const Text('Sign out',
                                style: TextStyle(fontSize: 13)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Sign in with Google to sync today’s Calendar, Inbox alerts, and Firebase history.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: rx.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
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
                          label: Text(googleAuth.isBusy
                              ? 'Signing in...'
                              : 'Sign in with Google'),
                        ),
                      ],
                    ),
                  ),
                ],
                if (googleAuth.error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Text(
                      googleAuth.error!,
                      style: TextStyle(fontSize: 12, color: rx.danger),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Background Sync ──────────────────────────────────────────────
          _SectionTitle(
            icon: Icons.sync_rounded,
            text: 'Background sync',
            trailing: bgActive ? 'Every 5 min' : 'Off',
            trailingColor: bgActive ? rx.success : rx.textMuted,
          ),
          const SizedBox(height: 8),
          OneUiCard(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Auto sync every 5 minutes',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: rx.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Event reminders, inbox, and new blog alerts',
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
                Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 11),
                  child: Row(
                    children: [
                      Icon(Icons.schedule_rounded,
                          size: 15, color: rx.textMuted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _lastBgSync != null
                              ? 'Last synced at ${DateFormat('HH:mm').format(_lastBgSync!)}'
                              : 'Not synced yet',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: rx.textSecondary,
                          ),
                        ),
                      ),
                      if (settings.bgSyncEnabled)
                        OutlinedButton.icon(
                          onPressed: _syncingNow ? null : _triggerBgSyncNow,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                          ),
                          icon: _syncingNow
                              ? SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: rx.accent,
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 15),
                          label: Text(
                            _syncingNow ? 'Syncing...' : 'Sync now',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Endpoints ────────────────────────────────────────────────────
          const _SectionTitle(icon: Icons.dns_outlined, text: 'Endpoints'),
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
                const SizedBox(height: 12),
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
                          () => _obscureHermesKey = !_obscureHermesKey),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          await ref
                              .read(settingsProvider.notifier)
                              .resetDefaults();
                          final defaults = ref.read(settingsProvider);
                          _statusUrlCtrl.text = defaults.statusBaseUrl;
                          _cloudUrlCtrl.text = defaults.cloudBaseUrl;
                          _hermesUrlCtrl.text = defaults.hermesBaseUrl;
                          _hermesApiKeyCtrl.text = defaults.hermesApiKey;
                          ref.read(hermesProvider.notifier).refreshModels();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Reset to defaults')),
                            );
                          }
                        },
                        child: const Text('Reset'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: () async {
                          await ref
                              .read(settingsProvider.notifier)
                              .updateUrls(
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
                          }
                        },
                        child: const Text('Save Endpoints'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Status Polling ───────────────────────────────────────────────
          const _SectionTitle(
            icon: Icons.speed_rounded,
            text: 'Status polling interval',
          ),
          const SizedBox(height: 8),
          OneUiCard(
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                for (final opt in const [
                  (label: '2s', sec: 2),
                  (label: '5s', sec: 5),
                  (label: '10s', sec: 10),
                  (label: '30s', sec: 30),
                  (label: 'Off', sec: 0),
                ])
                  Expanded(
                    child: GestureDetector(
                      onTap: () => ref
                          .read(settingsProvider.notifier)
                          .setStatusPollSeconds(opt.sec),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: settings.statusPollSeconds == opt.sec
                              ? rx.accent
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          opt.label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: settings.statusPollSeconds == opt.sec
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: settings.statusPollSeconds == opt.sec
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

          const SizedBox(height: 20),

          // ── Rexon Cloud ──────────────────────────────────────────────────
          _SectionTitle(
            icon: Icons.cloud_queue_rounded,
            text: 'Rexon Cloud',
            trailing: cloudState.isAuthenticated
                ? (cloudState.authMode == CloudAuthMode.apiKey
                    ? 'API key'
                    : 'Signed in')
                : 'Offline',
            trailingColor:
                cloudState.isAuthenticated ? rx.success : rx.textMuted,
          ),
          const SizedBox(height: 8),
          OneUiCard(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: cloudState.isAuthenticated
                              ? rx.success.withValues(alpha: 0.14)
                              : rx.card,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          cloudState.isAuthenticated
                              ? Icons.verified_user_outlined
                              : Icons.person_off_outlined,
                          size: 20,
                          color: cloudState.isAuthenticated
                              ? rx.success
                              : rx.textMuted,
                        ),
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
                                      : 'Open Cloud tab to connect'),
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
                  Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: googleAuth.isFirebaseLinked
                                ? rx.success
                                : rx.warning,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            googleAuth.isFirebaseLinked
                                ? 'Firebase sync: Hermes & SFTP active'
                                : 'Re-sign in once to link Firebase sync',
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textSecondary,
                            ),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => _runFirebaseSync(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 6),
                          ),
                          child: const Text('Sync',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, indent: 16, endIndent: 16, color: rx.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Row(
                      children: [
                        if (cloudState.authMode == CloudAuthMode.session) ...[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                showModalBottomSheet(
                                  context: context,
                                  isScrollControlled: true,
                                  backgroundColor: Colors.transparent,
                                  builder: (_) => const ApiKeysSheet(),
                                );
                              },
                              icon: const Icon(Icons.vpn_key_outlined, size: 16),
                              label: const Text('API Keys',
                                  style: TextStyle(fontSize: 13)),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                ref.read(cloudProvider.notifier).signOut(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: rx.danger,
                              side: BorderSide(
                                  color: rx.danger.withValues(alpha: 0.4)),
                            ),
                            icon: const Icon(Icons.logout_rounded, size: 16),
                            label: const Text('Sign out',
                                style: TextStyle(fontSize: 13)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 20),

          // ── Permissions ──────────────────────────────────────────────────
          const _SectionTitle(
            icon: Icons.security_rounded,
            text: 'Permissions',
          ),
          const SizedBox(height: 8),
          OneUiCard(
            child: Column(
              children: [
                _PermissionRow(
                  icon: Icons.sd_card_outlined,
                  title: 'Storage access',
                  subtitle: _storageGranted
                      ? 'Ready for SFTP & downloads'
                      : 'Needed for SFTP file transfers',
                  granted: _storageGranted,
                  onGrant: _requestStorage,
                ),
                Divider(height: 1, indent: 68, endIndent: 16, color: rx.border),
                _PermissionRow(
                  icon: Icons.wifi_find_rounded,
                  title: 'LAN discovery',
                  subtitle:
                      _locationGranted ? 'Wi-Fi subnet active' : 'Optional',
                  granted: _locationGranted,
                  onGrant: _requestLocation,
                ),
                Divider(height: 1, indent: 68, endIndent: 16, color: rx.border),
                _PermissionRow(
                  icon: Icons.notifications_active_outlined,
                  title: 'Notifications',
                  subtitle: _notificationsGranted
                      ? 'Event, mail & Hermes alerts active'
                      : 'Needed for background alerts',
                  granted: _notificationsGranted,
                  onGrant: _requestNotifications,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: () => ref
                .read(settingsProvider.notifier)
                .setOnboardingCompleted(false),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: const Text('Open Setup Wizard'),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? trailing;
  final Color? trailingColor;

  const _SectionTitle({
    required this.icon,
    required this.text,
    this.trailing,
    this.trailingColor,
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
              text,
              style: AppTheme.headerStyle(
                fontSize: 15,
                color: rx.textPrimary,
              ),
            ),
          ),
          if (trailing != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: (trailingColor ?? rx.textMuted).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                trailing!,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: trailingColor ?? rx.textMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool granted;
  final VoidCallback onGrant;

  const _PermissionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onGrant,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: granted ? rx.success.withValues(alpha: 0.14) : rx.card,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              icon,
              size: 20,
              color: granted ? rx.success : rx.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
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
                        horizontal: 14, vertical: 6),
                  ),
                  child: const Text('Allow', style: TextStyle(fontSize: 12)),
                ),
        ],
      ),
    );
  }
}
