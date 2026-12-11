import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';
import 'package:rexon_home/src/features/sftp/models/connection_config.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _fallbackR2Key =
      'rc_live_7d83a5160dba66d04c9983a688a58f31d706c58197890206';

  late final PageController _pageCtrl;
  int _pageIndex = 0;

  // Step 2: R2 Cloud
  late final TextEditingController _cloudUrlCtrl;
  late final TextEditingController _apiKeyCtrl;
  bool _obscureApiKey = true;
  bool _verifyingCloud = false;
  String? _cloudError;
  bool _cloudVerified = false;

  // Step 3: SFTP Login
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '22');
  final _userCtrl = TextEditingController(text: 'root');
  final _passCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  bool _obscureSftpPass = true;
  bool _connectingSftp = false;
  String? _sftpError;
  bool _sftpConnected = false;

  bool _notificationsGranted = false;

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController();

    final settings = ref.read(settingsProvider);
    final cloud = ref.read(cloudProvider);

    _cloudUrlCtrl = TextEditingController(text: settings.normalizedCloudUrl);
    _apiKeyCtrl = TextEditingController(
      text: (cloud.apiKey != null && cloud.apiKey!.isNotEmpty)
          ? cloud.apiKey!
          : _fallbackR2Key,
    );
    _cloudVerified = cloud.isAuthenticated;

    _prefillSavedSftp();
    _checkNotificationStatus();
  }

  Future<void> _checkNotificationStatus() async {
    final status = await BackgroundSyncService.getStatus();
    if (mounted) {
      setState(() => _notificationsGranted = status.hasPermission);
    }
  }

  Future<void> _prefillSavedSftp() async {
    final list = await CredentialStorage.getSavedConnections();
    if (!mounted) return;
    if (list.isNotEmpty) {
      final first = list.first;
      setState(() {
        _hostCtrl.text = first.host;
        _portCtrl.text = '${first.port}';
        _userCtrl.text = first.username;
        _passCtrl.text = first.password;
        _labelCtrl.text = first.label;
      });
    } else if (ref.read(sftpProvider).status == ConnectionStatus.connected) {
      setState(() => _sftpConnected = true);
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _cloudUrlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _labelCtrl.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    _pageCtrl.animateToPage(
      index.clamp(0, 2),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finishOnboarding() async {
    await BackgroundSyncService.requestNotificationPermission();
    await ref.read(settingsProvider.notifier).setOnboardingCompleted(true);
  }

  Future<void> _connectCloud() async {
    final url = _cloudUrlCtrl.text.trim();
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty) {
      setState(() => _cloudError = 'Enter your Rexon Cloud R2 API key.');
      return;
    }

    setState(() {
      _verifyingCloud = true;
      _cloudError = null;
    });

    try {
      await ref.read(settingsProvider.notifier).updateUrls(
            statusBaseUrl: ref.read(settingsProvider).statusBaseUrl,
            cloudBaseUrl: url.isEmpty ? 'https://cloud.rexonspace.in' : url,
          );
      ref.read(cloudProvider.notifier).setBaseUrl(
            url.isEmpty ? 'https://cloud.rexonspace.in' : url,
          );
      await ref.read(cloudProvider.notifier).signInWithApiKey(key);
      if (mounted) {
        setState(() {
          _verifyingCloud = false;
          _cloudVerified = true;
          _cloudError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _verifyingCloud = false;
          _cloudVerified = false;
          _cloudError = e.toString();
        });
      }
    }
  }

  Future<void> _connectSftp() async {
    final host = _hostCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 22;
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    final label = _labelCtrl.text.trim();

    if (host.isEmpty || user.isEmpty) {
      setState(() => _sftpError = 'Enter SFTP host and username.');
      return;
    }

    setState(() {
      _connectingSftp = true;
      _sftpError = null;
    });

    final res = await ref.read(sftpProvider.notifier).connect(
          host: host,
          port: port,
          username: user,
          password: pass,
        );

    if (!mounted) return;
    if (res.success) {
      await CredentialStorage.saveConnection(
        ConnectionConfig(
          id: '${host}_$user',
          label: label.isNotEmpty ? label : '$user@$host',
          host: host,
          port: port,
          username: user,
          password: pass,
        ),
      );
      setState(() {
        _connectingSftp = false;
        _sftpConnected = true;
        _sftpError = null;
      });
    } else {
      setState(() {
        _connectingSftp = false;
        _sftpConnected = false;
        _sftpError = res.message;
      });
    }
  }

  Widget _buildAnimatedSlide({
    required int index,
    required Widget child,
  }) {
    return AnimatedBuilder(
      animation: _pageCtrl,
      builder: (context, inner) {
        double offset = 0.0;
        if (_pageCtrl.hasClients && _pageCtrl.position.haveDimensions) {
          final current = _pageCtrl.page ?? _pageIndex.toDouble();
          offset = index - current;
        } else {
          offset = (index - _pageIndex).toDouble();
        }
        final clamped = offset.clamp(-1.0, 1.0);
        final opacity = (1.0 - clamped.abs() * 0.6).clamp(0.25, 1.0);
        final shiftX = clamped * 36.0;

        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(shiftX, 0),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final googleAuth = ref.watch(googleAuthProvider);
    final cloudState = ref.watch(cloudProvider);
    final settings = ref.watch(settingsProvider);
    final rx = context.rx;
    final isDark = context.isDark;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Clean One UI top header with expandable pill indicators
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
              child: Row(
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 3; i++)
                        GestureDetector(
                          onTap: () => _goToPage(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(right: 6),
                            height: 6,
                            width: i == _pageIndex ? 26 : 8,
                            decoration: BoxDecoration(
                              color: i == _pageIndex
                                  ? rx.accent
                                  : i < _pageIndex
                                      ? rx.accent.withValues(alpha: 0.45)
                                      : rx.border,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: isDark ? 'Light mode' : 'Dark mode',
                    onPressed: () => ref
                        .read(settingsProvider.notifier)
                        .setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark),
                    icon: Icon(
                      isDark
                          ? Icons.light_mode_outlined
                          : Icons.dark_mode_outlined,
                      size: 20,
                      color: rx.textSecondary,
                    ),
                  ),
                  TextButton(
                    onPressed: _finishOnboarding,
                    child: const Text('Skip'),
                  ),
                ],
              ),
            ),

            // Smooth slide pages
            Expanded(
              child: PageView(
                controller: _pageCtrl,
                onPageChanged: (idx) => setState(() => _pageIndex = idx),
                children: [
                  _buildAnimatedSlide(
                    index: 0,
                    child: _buildGoogleStep(googleAuth, settings),
                  ),
                  _buildAnimatedSlide(
                    index: 1,
                    child: _buildCloudStep(cloudState),
                  ),
                  _buildAnimatedSlide(
                    index: 2,
                    child: _buildSftpStep(),
                  ),
                ],
              ),
            ),

            // Bottom floating One UI navigation controls
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  if (_pageIndex > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _goToPage(_pageIndex - 1),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                        ),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: () {
                        if (_pageIndex < 2) {
                          _goToPage(_pageIndex + 1);
                        } else {
                          _finishOnboarding();
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      child: Text(
                        _pageIndex < 2 ? 'Continue' : 'Get started',
                        style: const TextStyle(fontSize: 15),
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

  Widget _buildGoogleStep(GoogleAuthState auth, AppSettings settings) {
    final rx = context.rx;
    final connected = auth.isSignedIn && auth.hasScopes;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _OnboardingHero(
          customIcon: Image.asset(
            'assets/images/nature.png',
            width: 40,
            height: 40,
            color: rx.accent,
            filterQuality: FilterQuality.medium,
          ),
          title: 'Welcome to Rexon Home',
          subtitle:
              'Your personal daily brief, live server monitor, cloud storage, and SFTP hub.',
          statusLabel: connected
              ? 'Google synced'
              : auth.isSignedIn
                  ? 'Permissions needed'
                  : null,
          statusColor: connected ? rx.success : rx.warning,
        ),

        const SizedBox(height: 18),

        // Quick Theme Selection Strip
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: rx.surface,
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
                          const SizedBox(width: 5),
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

        const SizedBox(height: 16),

        // Grouped Google + Alerts One UI Card
        OneUiCard(
          radius: 26,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (auth.isSignedIn) ...[
                      Row(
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
                              (auth.effectiveDisplayName?.isNotEmpty == true
                                      ? auth.effectiveDisplayName![0]
                                      : (auth.effectiveEmail.isNotEmpty
                                          ? auth.effectiveEmail[0]
                                          : 'G'))
                                  .toUpperCase(),
                              style: AppTheme.headerStyle(
                                fontSize: 17,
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
                                  auth.effectiveDisplayName ?? 'Google Account',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: rx.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  auth.effectiveEmail,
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
                      const SizedBox(height: 14),
                      if (!auth.hasScopes)
                        ElevatedButton(
                          onPressed: auth.isBusy
                              ? null
                              : () => ref
                                  .read(googleAuthProvider.notifier)
                                  .authorizeCalendarAndMail(),
                          child: const Text('Grant Calendar & Mail access'),
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: auth.isBusy
                              ? null
                              : () => ref
                                  .read(googleAuthProvider.notifier)
                                  .signOut(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: rx.danger,
                            side: BorderSide(
                                color: rx.danger.withValues(alpha: 0.35)),
                          ),
                          icon: const Icon(Icons.logout_rounded, size: 17),
                          label: const Text('Switch Google account'),
                        ),
                    ] else ...[
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: rx.accentSoft,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(Icons.account_circle_outlined,
                                size: 22, color: rx.accent),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Google Workspace',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: rx.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Calendar events, Gmail previews & Firebase sync',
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
                      ElevatedButton.icon(
                        onPressed: auth.isBusy
                            ? null
                            : () async {
                                await ref
                                    .read(googleAuthProvider.notifier)
                                    .signIn();
                                await _checkNotificationStatus();
                              },
                        icon: auth.isBusy
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: rx.onAccent),
                              )
                            : const Icon(Icons.login_rounded, size: 18),
                        label: Text(auth.isBusy
                            ? 'Connecting...'
                            : 'Sign in with Google'),
                      ),
                    ],
                    if (auth.error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        auth.error!,
                        style: TextStyle(fontSize: 12, color: rx.danger),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, indent: 18, endIndent: 18, color: rx.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 16, 14),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: (_notificationsGranted ? rx.success : rx.warning)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.notifications_active_outlined,
                        size: 19,
                        color: _notificationsGranted ? rx.success : rx.warning,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Notifications',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          Text(
                            'Event reminders, emails & uploads',
                            style: TextStyle(
                                fontSize: 12, color: rx.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (_notificationsGranted)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: rx.success.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Active',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: rx.success,
                          ),
                        ),
                      )
                    else
                      OutlinedButton(
                        onPressed: () async {
                          await BackgroundSyncService
                              .requestNotificationPermission();
                          await _checkNotificationStatus();
                        },
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                        ),
                        child: const Text('Allow',
                            style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCloudStep(CloudState cloud) {
    final rx = context.rx;
    final isReady = _cloudVerified || cloud.isAuthenticated;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _OnboardingHero(
          icon: Icons.cloud_done_outlined,
          title: 'Rexon Cloud R2',
          subtitle:
              'Host files directly on Cloudflare R2 and create short shareable links.',
          statusLabel: isReady ? 'Connected' : 'Optional',
          statusColor: isReady ? rx.success : rx.textSecondary,
        ),
        const SizedBox(height: 18),
        OneUiCard(
          radius: 26,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _cloudUrlCtrl,
                enabled: !_verifyingCloud,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Cloud endpoint URL',
                  hintText: 'https://cloud.rexonspace.in',
                  prefixIcon: Icon(Icons.link_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _apiKeyCtrl,
                enabled: !_verifyingCloud,
                obscureText: _obscureApiKey,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'API key',
                  hintText: 'rc_live_...',
                  prefixIcon: const Icon(Icons.vpn_key_outlined, size: 18),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureApiKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureApiKey = !_obscureApiKey),
                  ),
                ),
              ),
              if (_cloudError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _cloudError!,
                  style: TextStyle(fontSize: 12, color: rx.danger),
                ),
              ],
              if (isReady && _cloudError == null) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: rx.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded,
                          size: 16, color: rx.success),
                      const SizedBox(width: 8),
                      Text(
                        'Verified • ${cloud.totalCount} file(s) ready',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: rx.success,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _verifyingCloud ? null : _connectCloud,
                icon: _verifyingCloud
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: rx.onAccent),
                      )
                    : const Icon(Icons.verified_outlined, size: 18),
                label: Text(_verifyingCloud
                    ? 'Verifying key...'
                    : 'Verify & connect'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSftpStep() {
    final rx = context.rx;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        _OnboardingHero(
          icon: Icons.terminal_rounded,
          title: 'SFTP File Servers',
          subtitle:
              'Save your home server credentials for remote browsing and background transfers.',
          statusLabel: _sftpConnected ? 'Connected' : 'Optional',
          statusColor: _sftpConnected ? rx.success : rx.textSecondary,
        ),
        const SizedBox(height: 12),
        Center(
          child: ActionChip(
            avatar: Icon(Icons.dns_outlined, size: 15, color: rx.accent),
            label: const Text('Use homeserver.rexonspace.in'),
            onPressed: () => setState(() {
              _hostCtrl.text = 'homeserver.rexonspace.in';
              _labelCtrl.text = 'Rexon Home Server';
            }),
          ),
        ),
        const SizedBox(height: 12),
        OneUiCard(
          radius: 26,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _labelCtrl,
                enabled: !_connectingSftp,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Server label (optional)',
                  hintText: 'e.g. Home Server',
                  prefixIcon: Icon(Icons.bookmark_outline_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _hostCtrl,
                      enabled: !_connectingSftp,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: const InputDecoration(
                        labelText: 'Host / IP',
                        hintText: '192.168.1.x',
                        prefixIcon: Icon(Icons.computer_rounded, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _portCtrl,
                      enabled: !_connectingSftp,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: const InputDecoration(labelText: 'Port'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _userCtrl,
                enabled: !_connectingSftp,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Username',
                  prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _passCtrl,
                enabled: !_connectingSftp,
                obscureText: _obscureSftpPass,
                style: const TextStyle(fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureSftpPass
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureSftpPass = !_obscureSftpPass),
                  ),
                ),
              ),
              if (_sftpError != null) ...[
                const SizedBox(height: 10),
                Text(
                  _sftpError!,
                  style: TextStyle(fontSize: 12, color: rx.danger),
                ),
              ],
              if (_sftpConnected && _sftpError == null) ...[
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: rx.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle_rounded,
                          size: 16, color: rx.success),
                      const SizedBox(width: 8),
                      Text(
                        'Connected & profile saved',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: rx.success,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _connectingSftp ? null : _connectSftp,
                icon: _connectingSftp
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: rx.onAccent),
                      )
                    : const Icon(Icons.login_rounded, size: 18),
                label: Text(_connectingSftp
                    ? 'Connecting...'
                    : 'Connect & save profile'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OnboardingHero extends StatelessWidget {
  final IconData? icon;
  final Widget? customIcon;
  final String title;
  final String subtitle;
  final String? statusLabel;
  final Color statusColor;

  const _OnboardingHero({
    this.icon,
    this.customIcon,
    required this.title,
    required this.subtitle,
    this.statusLabel,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Column(
      children: [
        const SizedBox(height: 6),
        Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [rx.briefStart, rx.briefEnd],
            ),
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: rx.shadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: customIcon ?? Icon(icon, size: 36, color: rx.accent),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: AppTheme.headerStyle(
            fontSize: 26,
            color: rx.textPrimary,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: rx.textSecondary,
            ),
          ),
        ),
        if (statusLabel != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              statusLabel!,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: statusColor,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
