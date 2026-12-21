import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/main.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/firebase_sync_service.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/features/authenticator/providers/totp_provider.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/drive/providers/drive_provider.dart';
import 'package:rexon_home/src/features/email/providers/email_provider.dart';
import 'package:rexon_home/src/features/hermes/providers/hermes_provider.dart';
import 'package:rexon_home/src/features/home/providers/calendar_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_library_provider.dart';
import 'package:rexon_home/src/features/music/providers/music_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';
import 'package:rexon_home/src/features/sftp/providers/discovery_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/local_storage_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/features/status/providers/status_provider.dart';

/// Performs a complete local app reset ("Clear Data" equivalent) on logout
/// while leaving the user's remote Firestore backups untouched.
class AppResetService {
  AppResetService._();

  static const _storage = FlutterSecureStorage();

  static Future<void> _clearDirectoryContents(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Signs out of all accounts, clears all persisted local storage, caches,
  /// background sync/widget state, resets all providers, and returns to
  /// onboarding.
  static Future<void> performFullLogout(WidgetRef ref) async {
    // 1. Pop any pushed routes (modals, settings, sub-screens) first.
    rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);

    // 2. Disable background sync & disconnect live remote sessions.
    await BackgroundSyncService.configure(email: null, enabled: false);
    if (ref.read(sftpProvider).status == ConnectionStatus.connected) {
      try {
        await ref.read(sftpProvider.notifier).disconnect();
      } catch (_) {}
    }

    await Future.wait([
      ref.read(cloudProvider.notifier).signOut(),
      ref.read(googleAuthProvider.notifier).signOut(),
      ref.read(musicPlayerProvider.notifier).stopAndReset(),
      ref.read(musicLibraryProvider.notifier).resetForLogout(),
      FirebaseSyncService.signOut(),
    ]);

    // 3. Wipe every FlutterSecureStorage key (auth, R2 keys, SFTP, settings,
    //    calendar/mail/blog/home caches, Hermes chat history, TOTP vault keys).
    try {
      await _storage.deleteAll();
    } catch (_) {}

    // 4. Wipe disk/memory caches & native Android prefs/widgets.
    await ImageCacheService.clearAll();
    try {
      final tmp = await getTemporaryDirectory();
      await _clearDirectoryContents(tmp);
    } catch (_) {}
    try {
      final support = await getApplicationSupportDirectory();
      await _clearDirectoryContents(support);
    } catch (_) {}
    await BackgroundSyncService.clearAllLocalData();

    // 5. Reset settings & dispose/reset all in-memory Riverpod providers so zero
    //    stale user data remains in RAM.
    ref.read(skipAutoOnboardingBypassProvider.notifier).state = false;
    ref.read(settingsProvider.notifier).resetForFullLogout();

    ref.invalidate(homeProvider);
    ref.invalidate(calendarProvider);
    ref.invalidate(blogsProvider);
    ref.invalidate(hermesProvider);
    ref.invalidate(totpProvider);
    ref.invalidate(driveProvider);
    ref.invalidate(emailProvider);
    ref.invalidate(cloudProvider);
    ref.invalidate(sftpProvider);
    ref.invalidate(discoveryProvider);
    ref.invalidate(transferProvider);
    ref.invalidate(statusProvider);
    ref.invalidate(localStorageProvider);
    ref.invalidate(musicPlayerProvider);
    ref.invalidate(musicLibraryProvider);
  }
}

