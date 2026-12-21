import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/app_shell.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/music/services/music_audio_handler.dart';
import 'package:rexon_home/src/features/onboarding/screens/onboarding_screen.dart';
import 'package:rexon_home/src/rust/frb_generated.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

enum RootDestination {
  loading,
  onboarding,
  home,
}

RootDestination resolveRootDestination({
  required bool settingsLoaded,
  required bool onboardingCompleted,
  required bool authRestoring,
  required bool isSignedIn,
}) {
  if (!settingsLoaded || authRestoring) {
    return RootDestination.loading;
  }
  if (!isSignedIn || !onboardingCompleted) {
    return RootDestination.onboarding;
  }
  return RootDestination.home;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await RustLib.init();
  await RexonMusicAudioHandler.ensureInitialized();
  runApp(const ProviderScope(child: RexonHomeApp()));
}

class RexonHomeApp extends ConsumerWidget {
  const RexonHomeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final googleAuth = ref.watch(googleAuthProvider);

    final dest = resolveRootDestination(
      settingsLoaded: settings.isLoaded,
      onboardingCompleted: settings.onboardingCompleted,
      authRestoring: googleAuth.isRestoring,
      isSignedIn: googleAuth.isSignedIn,
    );

    final Widget home = switch (dest) {
      RootDestination.loading => const Scaffold(
          key: ValueKey('loading'),
          body: SizedBox.shrink(),
        ),
      RootDestination.onboarding =>
        const OnboardingScreen(key: ValueKey('onboarding')),
      RootDestination.home => const AppShell(key: ValueKey('shell')),
    };

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'Rexon Home',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: settings.themeMode,
      themeAnimationDuration: const Duration(milliseconds: 280),
      home: AnimatedSwitcher(
        duration: const Duration(milliseconds: 360),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final offset = Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(animation);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(position: offset, child: child),
          );
        },
        child: home,
      ),
    );
  }
}
