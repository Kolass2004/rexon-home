import 'dart:io';
import 'package:flutter/services.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

class _ActiveTransferJob {
  String title;
  String body;
  int progress;
  bool indeterminate;

  _ActiveTransferJob({
    required this.title,
    required this.body,
    this.progress = 0,
    this.indeterminate = true,
  });
}

class TransferNotificationService {
  static const _channel = MethodChannel('rexon_home/transfer_fg');
  static final Map<String, _ActiveTransferJob> _jobs = {};
  static DateTime _lastDispatch = DateTime.fromMillisecondsSinceEpoch(0);
  static int _lastSentPercent = -1;
  static bool _permChecked = false;

  static Future<void> _ensurePermissionRequested() async {
    if (!Platform.isAndroid || _permChecked) return;
    _permChecked = true;
    await BackgroundSyncService.requestNotificationPermission();
  }

  static Future<void> startJob({
    required String id,
    required String title,
    required String body,
  }) async {
    if (!Platform.isAndroid) return;
    await _ensurePermissionRequested();
    _jobs[id] = _ActiveTransferJob(
      title: title,
      body: body,
      progress: 0,
      indeterminate: true,
    );
    await _dispatchCurrent(force: true);
  }

  static Future<void> updateJob({
    required String id,
    required String title,
    required String body,
    required int progress,
    bool indeterminate = false,
  }) async {
    if (!Platform.isAndroid) return;
    final clamped = progress.clamp(0, 100);
    _jobs[id] = _ActiveTransferJob(
      title: title,
      body: body,
      progress: clamped,
      indeterminate: indeterminate,
    );
    await _dispatchCurrent(force: false);
  }

  static Future<void> finishJob({
    required String id,
    required String finishTitle,
    required String finishBody,
    bool isError = false,
  }) async {
    if (!Platform.isAndroid) return;
    _jobs.remove(id);

    if (_jobs.isNotEmpty) {
      await _dispatchCurrent(force: true);
      return;
    }

    _lastSentPercent = -1;
    try {
      await _channel.invokeMethod('finish', {
        'title': finishTitle,
        'body': finishBody,
        'isError': isError,
      });
    } catch (_) {}
  }

  static Future<void> _dispatchCurrent({required bool force}) async {
    if (_jobs.isEmpty) return;

    final int avgProgress = _jobs.values
            .map((j) => j.progress)
            .fold<int>(0, (a, b) => a + b) ~/
        _jobs.length;
    final anyIndeterminate =
        _jobs.values.every((j) => j.indeterminate);

    final now = DateTime.now();
    if (!force &&
        now.difference(_lastDispatch).inMilliseconds < 400 &&
        (avgProgress - _lastSentPercent).abs() < 2) {
      return;
    }
    _lastDispatch = now;
    _lastSentPercent = avgProgress;

    final String title;
    final String body;
    if (_jobs.length == 1) {
      final only = _jobs.values.first;
      title = only.title;
      body = only.body;
    } else {
      title = 'Uploading ${_jobs.length} files ($avgProgress%)';
      body = _jobs.values.map((j) => '${j.title} (${j.progress}%)').join(' • ');
    }

    try {
      await _channel.invokeMethod('update', {
        'title': title,
        'body': body,
        'progress': avgProgress,
        'indeterminate': anyIndeterminate,
      });
    } catch (_) {}
  }
}

