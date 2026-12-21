import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/services/yt_music_auth_service.dart';
import 'package:rexon_home/src/features/music/widgets/music_artwork.dart';
import 'package:webview_flutter/webview_flutter.dart';

const String _kYtCfgProbeJs = '''
(function () {
  try {
    if (!window.ytcfg || !window.ytcfg.get) return JSON.stringify(null);
    var get = function (k) {
      var v = window.ytcfg.get(k);
      return (v === undefined || v === null || v === '') ? null : String(v);
    };
    return JSON.stringify({
      loggedIn: String(!!window.ytcfg.get('LOGGED_IN')),
      pageId: get('DELEGATED_SESSION_ID'),
      dataSyncId: get('DATASYNC_ID'),
      authUser: get('SESSION_INDEX'),
      visitorData: get('VISITOR_DATA'),
      clientVersion: get('INNERTUBE_CLIENT_VERSION')
    });
  } catch (e) {
    return JSON.stringify(null);
  }
})();
''';

class YtMusicLoginScreen extends ConsumerStatefulWidget {
  const YtMusicLoginScreen({super.key});

  @override
  ConsumerState<YtMusicLoginScreen> createState() => _YtMusicLoginScreenState();
}

class _YtMusicLoginScreenState extends ConsumerState<YtMusicLoginScreen> {
  late final WebViewController _controller;
  bool _capturing = false;
  bool _hasLandedOnYtMusic = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onPageFinished: (url) async {
            if (url.startsWith('https://music.youtube.com')) {
              if (mounted) setState(() => _hasLandedOnYtMusic = true);
              await _tryAutoCapture();
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(kYtMusicLoginUrl));
  }

  Future<void> _tryAutoCapture() async {
    if (_capturing) return;
    final cookie = await YtMusicAuthService.getNativeWebViewCookies(kYtMusicOrigin);
    if (!hasSapisidCookie(cookie)) return;
    final cfg = await _readYtCfg();
    if (cfg?['loggedIn'] != 'true') return;
    await _finishCapture(cookie, cfg);
  }

  Future<Map<String, dynamic>?> _readYtCfg() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(_kYtCfgProbeJs);
      var str = raw.toString();
      if (str.startsWith('"') && str.endsWith('"')) {
        str = jsonDecode(str) as String;
      }
      final parsed = jsonDecode(str);
      return parsed is Map<String, dynamic> ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _manualCapture() async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      var cookie = await YtMusicAuthService.getNativeWebViewCookies(kYtMusicOrigin);
      if (!hasSapisidCookie(cookie)) {
        cookie = await YtMusicAuthService.getNativeWebViewCookies(kYoutubeOrigin);
      }
      if (!hasSapisidCookie(cookie)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Complete Google sign-in until YouTube Music loads first.'),
            ),
          );
        }
        return;
      }
      final cfg = await _readYtCfg();
      await _finishCapture(cookie, cfg);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _finishCapture(String cookie, Map<String, dynamic>? cfg) async {
    if (_capturing) return;
    setState(() => _capturing = true);
    try {
      final pageId = cfg?['pageId'] as String?;
      final dataSyncId = pageId ?? normalizeDataSyncId(cfg?['dataSyncId'] as String?);
      await ref.read(musicLibraryProvider.notifier).completeYtMusicLogin(
            cookie: cookie,
            pageId: pageId,
            dataSyncId: dataSyncId,
            authUser: cfg?['authUser'] as String?,
            visitorData: cfg?['visitorData'] as String?,
            clientVersion: cfg?['clientVersion'] as String?,
          );
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Signed in to YouTube Music')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sign-in check failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        elevation: 0,
        title: const Text('YouTube Music Sign In'),
        actions: [
          if (_hasLandedOnYtMusic)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.tonal(
                onPressed: _capturing ? null : _manualCapture,
                child: _capturing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Connect'),
              ),
            ),
        ],
        bottom: _progress > 0 && _progress < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: LinearProgressIndicator(
                  value: _progress,
                  color: Colors.white,
                ),
              )
            : null,
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}

Future<void> showMusicAccountSheet(BuildContext context, WidgetRef ref) async {
  final rx = context.rx;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: rx.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => Consumer(
      builder: (_, ref, _) {
        final lib = ref.watch(musicLibraryProvider);
        final active = lib.activeAccount;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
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
                  'YouTube Music Account',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                if (active != null) ...[
                  OneUiCard(
                    padding: const EdgeInsets.all(14),
                    color: rx.card,
                    child: Row(
                      children: [
                        MusicArtwork(
                          url: active.avatarUrl,
                          size: 48,
                          circular: true,
                          fallbackIcon: Icons.person_rounded,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                active.name,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                  color: rx.textPrimary,
                                ),
                              ),
                              if (active.email != null)
                                Text(
                                  active.email!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: rx.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh channels',
                          onPressed: () => ref
                              .read(musicLibraryProvider.notifier)
                              .refreshAccountProfile(),
                          icon: Icon(
                            Icons.sync_rounded,
                            color: musicMonoAccent(ctx),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sign out',
                          onPressed: () {
                            Navigator.pop(ctx);
                            unawaited(ref
                                .read(musicLibraryProvider.notifier)
                                .signOutYtMusic(active.id));
                          },
                          icon: Icon(Icons.logout_rounded, color: rx.danger),
                        ),
                      ],
                    ),
                  ),
                  if (active.channels.length > 1) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Channels & Brand Accounts',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: rx.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ...active.channels.map((ch) => ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                          leading: MusicArtwork(
                            url: ch.avatarUrl,
                            size: 40,
                            circular: true,
                            fallbackIcon: Icons.account_circle_rounded,
                          ),
                          title: Text(ch.name),
                          subtitle: ch.handle != null ? Text(ch.handle!) : null,
                          trailing: ch.isSelected
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: musicMonoAccent(ctx),
                                )
                              : null,
                          onTap: () {
                            Navigator.pop(ctx);
                            unawaited(ref
                                .read(musicLibraryProvider.notifier)
                                .selectBrandChannel(ch));
                          },
                        )),
                  ],
                ] else
                  OneUiCard(
                    padding: const EdgeInsets.all(16),
                    color: rx.card,
                    child: Text(
                      'Sign in to YouTube Music to sync your playlists, liked songs, listening history, and personalized mixes.',
                      style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await Navigator.of(context).push(
                        MaterialPageRoute<bool>(
                          builder: (_) => const YtMusicLoginScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.login_rounded),
                    label: Text(
                      active != null ? 'Add / Switch Google Account' : 'Sign in with Google',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
