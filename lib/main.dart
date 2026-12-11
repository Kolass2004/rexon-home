import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/app_shell.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/onboarding/screens/onboarding_screen.dart';
import 'package:rexon_home/src/rust/frb_generated.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  await RustLib.init();
  runApp(const ProviderScope(child: RexonHomeApp()));
}

class RexonHomeApp extends ConsumerWidget {
  const RexonHomeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    Widget home;
    if (!settings.isLoaded) {
      home = const Scaffold(
        key: ValueKey('loading'),
        body: SizedBox.shrink(),
      );
    } else if (!settings.onboardingCompleted) {
      home = const OnboardingScreen(key: ValueKey('onboarding'));
    } else {
      home = const AppShell(key: ValueKey('shell'));
    }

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
