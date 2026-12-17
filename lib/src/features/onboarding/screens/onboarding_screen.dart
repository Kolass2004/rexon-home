import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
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
  bool _checkingFirestore = false;

  // Step 2: Rexon Cloud R2 (optional)
  late final TextEditingController _cloudUrlCtrl;
  late final TextEditingController _apiKeyCtrl;
  bool _obscureApiKey = true;
  bool _verifyingCloud = false;
  String? _cloudError;
  bool _cloudVerified = false;

  // Step 3: SFTP Server (optional)
  final _hostCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '22');
  final _userCtrl = TextEditingController(text: 'root');
  final _passCtrl = TextEditingController();
  final _labelCtrl = TextEditingController();
  bool _obscureSftpPass = true;
  bool _connectingSftp = false;
  String? _sftpError;
  bool _sftpConnected = false;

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

    unawaited(_prefillSavedSftp());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final auth = ref.read(googleAuthProvider);
      final skipBypass = ref.read(skipAutoOnboardingBypassProvider);
      if (auth.isSignedIn && !skipBypass) {
        unawaited(_handleSignedInAccount(advanceIfEmpty: false));
      }
    });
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
    final target = index.clamp(0, 2);
    if (target > 0 && !ref.read(googleAuthProvider).isSignedIn) {
      return;
    }
    _pageCtrl.animateToPage(
      target,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finishOnboarding() async {
    if (!ref.read(googleAuthProvider).isSignedIn) return;
    ref.read(skipAutoOnboardingBypassProvider.notifier).state = false;
    await BackgroundSyncService.requestNotificationPermission();
    await ref.read(settingsProvider.notifier).setOnboardingCompleted(true);
  }

  Future<void> _signInWithGoogle() async {
    await ref.read(googleAuthProvider.notifier).signIn();
    if (!mounted) return;
    if (ref.read(googleAuthProvider).isSignedIn) {
      await _handleSignedInAccount(advanceIfEmpty: true);
    }
  }

  Future<void> _handleSignedInAccount({required bool advanceIfEmpty}) async {
    if (!mounted) return;
    setState(() => _checkingFirestore = true);
    final hasExisting = await FirebaseSyncService.hasExistingUserData();
    if (!mounted) return;

    if (hasExisting) {
      unawaited(CredentialStorage.syncWithFirebase());
      await _finishOnboarding();
      return;
    }

    setState(() => _checkingFirestore = false);
    if (advanceIfEmpty && _pageIndex == 0) {
      _goToPage(1);
    }
  }

  Future<void> _switchAccount() async {
    await Future.wait([
      ref.read(cloudProvider.notifier).signOut(),
      ref.read(googleAuthProvider.notifier).signOut(),
    ]);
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
      final normalized = url.isEmpty ? 'https://cloud.rexonspace.in' : url;
      await ref.read(settingsProvider.notifier).updateUrls(
            statusBaseUrl: ref.read(settingsProvider).statusBaseUrl,
            cloudBaseUrl: normalized,
          );
      ref.read(cloudProvider.notifier).setBaseUrl(normalized);
      await ref.read(cloudProvider.notifier).signInWithApiKey(key);
      if (!mounted) return;
      setState(() {
        _verifyingCloud = false;
        _cloudVerified = true;
        _cloudError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifyingCloud = false;
        _cloudVerified = false;
        _cloudError = e.toString();
      });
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

  String _warmWelcomeLabel() {
    final h = DateTime.now().hour;
    if (h < 5) return 'Quiet night';
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    if (h < 22) return 'Good evening';
    return 'Good night';
  }

  @override
  Widget build(BuildContext context) {
    final googleAuth = ref.watch(googleAuthProvider);
    final cloudState = ref.watch(cloudProvider);
    final rx = context.rx;
    final isDark = context.isDark;
    final canLeaveStep1 = googleAuth.isSignedIn && !_checkingFirestore;

    // One UI 9 soft ambient multi-stop gradient palette
    final topGrad = isDark
        ? switch (_pageIndex) {
            0 => const Color(0xFF0E1B3A),
            1 => const Color(0xFF0F223D),
            _ => const Color(0xFF141834),
          }
        : switch (_pageIndex) {
            0 => const Color(0xFFE7EEFF),
            1 => const Color(0xFFE6F4FF),
            _ => const Color(0xFFEEEAFF),
          };
    final midGrad = isDark
        ? const Color(0xFF0A0F1E)
        : switch (_pageIndex) {
            0 => const Color(0xFFF3EEFF),
            1 => const Color(0xFFF0F6FF),
            _ => const Color(0xFFF5F3FF),
          };
    final bottomGrad = rx.bg;

    return Scaffold(
      body: Stack(
        children: [
          // Soft One UI ambient gradient canvas
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [topGrad, midGrad, bottomGrad],
                  stops: const [0.0, 0.42, 0.92],
                ),
              ),
            ),
          ),

          // Subtle One UI luminous aura orb in upper viewing zone
          Positioned(
            top: -90,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      rx.accent.withValues(alpha: isDark ? 0.22 : 0.16),
                      rx.accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // Top One UI indicator & theme bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 12, 14, 4),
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
                                width: i == _pageIndex ? 24 : 7,
                                decoration: BoxDecoration(
                                  color: i == _pageIndex
                                      ? rx.accent
                                      : i < _pageIndex
                                          ? rx.accent.withValues(alpha: 0.42)
                                          : rx.textMuted.withValues(alpha: 0.28),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Spacer(),
                      Container(
                        decoration: BoxDecoration(
                          color: rx.surface.withValues(alpha: isDark ? 0.55 : 0.72),
                          shape: BoxShape.circle,
                        ),
                        child: IconButton(
                          tooltip: isDark ? 'Light mode' : 'Dark mode',
                          onPressed: () => ref
                              .read(settingsProvider.notifier)
                              .setThemeMode(
                                  isDark ? ThemeMode.light : ThemeMode.dark),
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            size: 19,
                            color: rx.textSecondary,
                          ),
                        ),
                      ),
                      if (canLeaveStep1 && _pageIndex > 0) ...[
                        const SizedBox(width: 4),
                        TextButton(
                          onPressed: _finishOnboarding,
                          child: const Text('Skip'),
                        ),
                      ],
                    ],
                  ),
                ),

                // Swipe pages (locked on Step 1 until signed in)
                Expanded(
                  child: PageView(
                    controller: _pageCtrl,
                    physics: canLeaveStep1
                        ? const PageScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    onPageChanged: (idx) => setState(() => _pageIndex = idx),
                    children: [
                      _buildGoogleStep(googleAuth),
                      _buildCloudStep(cloudState),
                      _buildSftpStep(),
                    ],
                  ),
                ),

                // Bottom One UI thumb-friendly action bar for steps 2 & 3
                if (canLeaveStep1 && _pageIndex > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _goToPage(_pageIndex - 1),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 54),
                              backgroundColor:
                                  rx.surface.withValues(alpha: isDark ? 0.5 : 0.7),
                              shape: const StadiumBorder(),
                            ),
                            child: const Text('Back'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            onPressed: () {
                              if (_pageIndex < 2) {
                                _goToPage(_pageIndex + 1);
                              } else {
                                unawaited(_finishOnboarding());
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 54),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              _pageIndex < 2 ? 'Continue' : 'Get started',
                              style: const TextStyle(fontSize: 15.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoogleStep(GoogleAuthState auth) {
    final rx = context.rx;
    final isDark = context.isDark;
    final busy = auth.isBusy || _checkingFirestore;

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Column(
        children: [
          // ── Upper One UI Viewing Area ────────────────────────────────────
          const Spacer(flex: 2),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(
              color: rx.surface.withValues(alpha: isDark ? 0.55 : 0.78),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.10 : 0.65),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.wb_twilight_rounded,
                  size: 14,
                  color: rx.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  '${_warmWelcomeLabel()} • Welcome',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  rx.surface.withValues(alpha: isDark ? 0.92 : 0.98),
                  rx.accentSoft.withValues(alpha: isDark ? 0.45 : 0.75),
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.85),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: rx.accent.withValues(alpha: isDark ? 0.24 : 0.16),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            padding: const EdgeInsets.all(18),
            child: Image.asset(
              'assets/images/nature.png',
              color: rx.accent,
              filterQuality: FilterQuality.medium,
            ),
          ),
          const SizedBox(height: 26),
          Text(
            'Welcome to\nRexon Home',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: AppTheme.headerFont,
              fontSize: 32,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.9,
              color: rx.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'Your personal daily brief, Drive & Cloud files, and servers — calmly unified.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.45,
                color: rx.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: const [
              _WarmFeatureChip(icon: Icons.auto_awesome_rounded, label: 'Now Brief'),
              _WarmFeatureChip(icon: Icons.cloud_queue_rounded, label: 'Drive & R2'),
              _WarmFeatureChip(icon: Icons.shield_outlined, label: '2FA Vault'),
            ],
          ),

          const Spacer(flex: 3),

          // ── Lower One UI Interaction Area ────────────────────────────────
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            decoration: BoxDecoration(
              color: rx.surface.withValues(alpha: isDark ? 0.78 : 0.90),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.8),
              ),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: rx.shadow,
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (auth.isSignedIn && !_checkingFirestore) ...[
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 21,
                        backgroundColor: rx.accentSoft,
                        child: Text(
                          (auth.effectiveDisplayName?.isNotEmpty == true
                                  ? auth.effectiveDisplayName![0]
                                  : (auth.effectiveEmail.isNotEmpty
                                      ? auth.effectiveEmail[0]
                                      : 'G'))
                              .toUpperCase(),
                          style: AppTheme.headerStyle(
                            fontSize: 16,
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
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              auth.effectiveEmail,
                              style: TextStyle(
                                fontSize: 12,
                                color: rx.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.check_circle_rounded,
                          color: rx.success, size: 20),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => _goToPage(1),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      shape: const StadiumBorder(),
                    ),
                    child:
                        const Text('Continue', style: TextStyle(fontSize: 15.5)),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: busy ? null : _switchAccount,
                    child: Text(
                      'Switch Google account',
                      style: TextStyle(fontSize: 13, color: rx.textMuted),
                    ),
                  ),
                ] else ...[
                  ElevatedButton(
                    onPressed: busy ? null : _signInWithGoogle,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: rx.accent,
                      foregroundColor: rx.onAccent,
                      elevation: 0,
                      shape: const StadiumBorder(),
                    ),
                    child: busy
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: rx.onAccent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Text(
                                _checkingFirestore
                                    ? 'Restoring from Firestore...'
                                    : 'Signing in...',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 26,
                                height: 26,
                                decoration: const BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                ),
                                padding: const EdgeInsets.all(4.5),
                                child: SvgPicture.asset(
                                  'assets/logos/google.svg',
                                ),
                              ),
                              const SizedBox(width: 12),
                              const Text(
                                'Continue with Google',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Sign in to continue. Saved Firestore data restores automatically.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: rx.textMuted),
                  ),
                ],
                if (auth.error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    auth.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: rx.danger),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudStep(CloudState cloud) {
    final rx = context.rx;
    final isDark = context.isDark;
    final isReady = _cloudVerified || cloud.isAuthenticated;

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
      children: [
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: rx.accentSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.cloud_done_rounded, size: 28, color: rx.accent),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Rexon Cloud',
          style: AppTheme.headerStyle(fontSize: 28, color: rx.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Connect your Cloudflare R2 storage for instant short links, or skip for later.',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: rx.textSecondary,
          ),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: rx.surface.withValues(alpha: isDark ? 0.82 : 0.94),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.75),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: rx.shadow,
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _cloudUrlCtrl,
                enabled: !_verifyingCloud,
                style: const TextStyle(fontSize: 13.5),
                decoration: const InputDecoration(
                  labelText: 'Endpoint URL',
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
                Row(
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
              ],
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: _verifyingCloud ? null : _connectCloud,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: const StadiumBorder(),
                ),
                icon: _verifyingCloud
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.verified_outlined, size: 18),
                label: Text(_verifyingCloud ? 'Verifying...' : 'Verify key'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSftpStep() {
    final rx = context.rx;
    final isDark = context.isDark;

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 24),
      children: [
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: rx.accentSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(Icons.dns_rounded, size: 28, color: rx.accent),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Home Server',
          style: AppTheme.headerStyle(fontSize: 28, color: rx.textPrimary),
        ),
        const SizedBox(height: 6),
        Text(
          'Save an SFTP server to browse files and run background uploads (optional).',
          style: TextStyle(
            fontSize: 14,
            height: 1.4,
            color: rx.textSecondary,
          ),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: Icon(Icons.bolt_rounded, size: 16, color: rx.accent),
            label: const Text('Use homeserver.rexonspace.in'),
            onPressed: () => setState(() {
              _hostCtrl.text = 'homeserver.rexonspace.in';
              _labelCtrl.text = 'Rexon Home Server';
            }),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: rx.surface.withValues(alpha: isDark ? 0.82 : 0.94),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.75),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: rx.shadow,
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _hostCtrl,
                      enabled: !_connectingSftp,
                      style: const TextStyle(fontSize: 13.5),
                      decoration: const InputDecoration(
                        labelText: 'Host',
                        hintText: 'homeserver.rexonspace.in',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 1,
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.check_circle_rounded,
                        size: 16, color: rx.success),
                    const SizedBox(width: 8),
                    Text(
                      'Connected & saved',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: rx.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: _connectingSftp ? null : _connectSftp,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  shape: const StadiumBorder(),
                ),
                icon: _connectingSftp
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.terminal_rounded, size: 18),
                label: Text(_connectingSftp ? 'Connecting...' : 'Test & save'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WarmFeatureChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _WarmFeatureChip({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: rx.surface.withValues(alpha: isDark ? 0.55 : 0.72),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: Colors.white.withValues(alpha: isDark ? 0.08 : 0.65),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: rx.accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: rx.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
