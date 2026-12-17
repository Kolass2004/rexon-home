import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class BackgroundSyncService {
  static const _channel = MethodChannel('rexon_home/sync');

  static Future<bool> requestNotificationPermission() async {
    try {
      final status = await Permission.notification.status;
      if (status.isGranted) return true;
      final res = await Permission.notification.request();
      return res.isGranted;
    } catch (_) {
      return false;
    }
  }

  static Future<void> configure({
    required String? email,
    required bool enabled,
    List<String>? seedMailIds,
    List<String>? seedEndedEventKeys,
    List<String>? seedBlogIds,
  }) async {
    try {
      await _channel.invokeMethod('configureSync', {
        'email': email,
        'enabled': enabled,
        'seedMailIds': ?seedMailIds,
        'seedEndedEventKeys': ?seedEndedEventKeys,
        'seedBlogIds': ?seedBlogIds,
      });
    } catch (_) {}
  }

  static Future<void> seedKnownItems({
    List<String> mailIds = const [],
    List<String> endedEventKeys = const [],
    List<String> blogIds = const [],
    List<String> hermesCronIds = const [],
  }) async {
    if (mailIds.isEmpty &&
        endedEventKeys.isEmpty &&
        blogIds.isEmpty &&
        hermesCronIds.isEmpty) {
      return;
    }
    try {
      await _channel.invokeMethod('seedKnownItems', {
        'mailIds': mailIds,
        'endedEventKeys': endedEventKeys,
        'blogIds': blogIds,
        'hermesCronIds': hermesCronIds,
      });
    } catch (_) {}
  }

  static Future<void> configureHermes({
    required String baseUrl,
    required String apiKey,
  }) async {
    try {
      await _channel.invokeMethod('configureHermes', {
        'baseUrl': baseUrl,
        'apiKey': apiKey,
      });
    } catch (_) {}
  }

  static Future<bool> syncNow() async {
    try {
      final ok = await _channel.invokeMethod<bool>('syncNow');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Clears native Android sync preferences, widget snapshots, and temp caches.
  static Future<void> clearAllLocalData() async {
    try {
      await _channel.invokeMethod('clearAllLocalData');
    } catch (_) {}
  }

  static Future<({bool enabled, DateTime? lastSync, bool hasPermission})>
      getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getSyncStatus');
      final enabled = (raw?['enabled'] as bool?) ?? true;
      final lastMs = (raw?['lastSyncMs'] as num?)?.toInt() ?? 0;
      final perm = (raw?['hasNotificationPermission'] as bool?) ?? false;
      return (
        enabled: enabled,
        lastSync: lastMs > 0 ? DateTime.fromMillisecondsSinceEpoch(lastMs) : null,
        hasPermission: perm,
      );
    } catch (_) {
      return (enabled: true, lastSync: null, hasPermission: false);
    }
  }
}
