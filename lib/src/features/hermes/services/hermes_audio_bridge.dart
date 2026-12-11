import 'dart:io';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';

class HermesAudioBridge {
  static const _channel = MethodChannel('rexon_home/audio');

  static Future<bool> requestMicPermission() async {
    if (!Platform.isAndroid) return false;
    final st = await Permission.microphone.status;
    if (st.isGranted) return true;
    final res = await Permission.microphone.request();
    return res.isGranted;
  }

  static Future<String?> startRecording() async {
    try {
      return await _channel.invokeMethod<String>('startRecord');
    } catch (_) {
      return null;
    }
  }

  static Future<HermesAttachment?> stopRecording() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('stopRecord');
      if (raw == null) return null;
      final path = raw['path'] as String?;
      if (path == null || path.isEmpty) return null;
      return HermesAttachment(
        id: 'aud_${DateTime.now().millisecondsSinceEpoch}',
        kind: HermesAttachmentKind.audio,
        name: (raw['name'] as String?) ?? 'voice_note.m4a',
        path: path,
        size: (raw['size'] as num?)?.toInt() ?? 0,
        mimeType: 'audio/mp4',
        durationMs: (raw['durationMs'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancelRecording() async {
    try {
      await _channel.invokeMethod('cancelRecord');
    } catch (_) {}
  }

  static Future<int?> playAudio(String path) async {
    try {
      return await _channel.invokeMethod<int>('playAudio', {'path': path});
    } catch (_) {
      return null;
    }
  }

  static Future<void> stopAudio() async {
    try {
      await _channel.invokeMethod('stopAudio');
    } catch (_) {}
  }
}

