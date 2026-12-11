import 'dart:io';
import 'package:flutter/services.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

class HermesNotificationService {
  HermesNotificationService._();

  static const _channel = MethodChannel('rexon_home/hermes_notif');

  static Future<void> startBackgroundRun(String title) async {
    if (!Platform.isAndroid) return;
    await BackgroundSyncService.requestNotificationPermission();
    try {
      await _channel.invokeMethod('startBackgroundRun', {
        'title': title.trim().isEmpty ? 'Waiting for Hermes response' : title.trim(),
      });
    } catch (_) {}
  }

  static Future<void> stopBackgroundRun() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('stopBackgroundRun');
    } catch (_) {}
  }

  static Future<void> notifyReply({
    required String sessionId,
    required String title,
    required String body,
    bool isError = false,
  }) async {
    if (!Platform.isAndroid) return;
    await BackgroundSyncService.requestNotificationPermission();
    final compactBody = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    final clipped = compactBody.length > 280
        ? '${compactBody.substring(0, 277)}...'
        : (compactBody.isEmpty ? 'Response ready' : compactBody);
    try {
      await _channel.invokeMethod('notifyReply', {
        'sessionId': sessionId,
        'title': title.trim().isEmpty ? 'Hermes Replied' : title.trim(),
        'body': clipped,
        'isError': isError,
      });
    } catch (_) {}
  }

  static Future<String?> getInitialOpenSessionId() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('getInitialOpenSession');
    } catch (_) {
      return null;
    }
  }

  static void listenOpenSession(void Function(String sessionId) onOpen) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openSession') {
        final args = call.arguments;
        if (args is String) {
          onOpen(args);
        } else if (args is Map && args['sessionId'] is String) {
          onOpen(args['sessionId'] as String);
        } else {
          onOpen('');
        }
      }
    });
  }
}

