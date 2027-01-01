import 'dart:async';
import 'package:flutter_riverpod/legacy.dart';
import 'package:rexon_home/src/core/services/transfer_notification_service.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/rust/api/transfer.dart';

class TransferItem {
  final String id;
  final String fileName;
  final TransferDirection direction;
  final String localPath;
  final String remotePath;
  final TransferProgress? progress;
  final bool isCancelled;

  TransferItem({
    required this.id,
    required this.fileName,
    required this.direction,
    required this.localPath,
    required this.remotePath,
    this.progress,
    this.isCancelled = false,
  });

  TransferItem copyWith({
    TransferProgress? progress,
    bool? isCancelled,
  }) {
    return TransferItem(
      id: id,
      fileName: fileName,
      direction: direction,
      localPath: localPath,
      remotePath: remotePath,
      progress: progress ?? this.progress,
      isCancelled: isCancelled ?? this.isCancelled,
    );
  }
}

class TransferState {
  final List<TransferItem> transfers;

  TransferState({this.transfers = const []});

  int get activeCount => transfers
      .where((t) =>
          t.progress != null &&
          !t.progress!.isComplete &&
          !t.isCancelled &&
          t.progress!.error.isEmpty)
      .length;

  double get totalSpeedBytesPerSec => transfers
      .where((t) =>
          t.progress != null && !t.progress!.isComplete && !t.isCancelled)
      .fold(0.0, (sum, t) => sum + (t.progress?.speedBytesPerSec ?? 0.0));
}

class TransferNotifier extends StateNotifier<TransferState> {
  TransferNotifier() : super(TransferState());

  final Map<String, StreamSubscription<TransferProgress>> _subscriptions = {};

  void startUpload({
    required String localPath,
    required String remotePath,
    required String fileName,
  }) {
    final safeName = Formatters.sanitizePathSegment(fileName, fallback: 'upload');
    final id = 'upload_${DateTime.now().millisecondsSinceEpoch}_$safeName';
    final fullRemotePath = remotePath.endsWith('/')
        ? '$remotePath$safeName'
        : '$remotePath/$safeName';

    final item = TransferItem(
      id: id,
      fileName: safeName,
      direction: TransferDirection.localToRemote,
      localPath: localPath,
      remotePath: fullRemotePath,
    );

    _initTransfer(item);
  }

  void startDownload({
    required String remotePath,
    required String localPath,
    required String fileName,
  }) {
    final safeName =
        Formatters.sanitizePathSegment(fileName, fallback: 'download');
    final fullLocalPath = '$localPath/$safeName';
    if (!Formatters.isPathWithin(localPath, fullLocalPath)) {
      throw ArgumentError('Unsafe download filename: $fileName');
    }
    final id = 'download_${DateTime.now().millisecondsSinceEpoch}_$safeName';

    final item = TransferItem(
      id: id,
      fileName: safeName,
      direction: TransferDirection.remoteToLocal,
      localPath: fullLocalPath,
      remotePath: remotePath,
    );

    _initTransfer(item);
  }

  void _initTransfer(TransferItem item) {
    state = TransferState(transfers: [...state.transfers, item]);

    final actionLabel = item.direction == TransferDirection.localToRemote
        ? 'SFTP Upload'
        : 'SFTP Download';
    TransferNotificationService.startJob(
      id: item.id,
      title: '$actionLabel: ${item.fileName}',
      body: 'Starting transfer...',
    );

    try {
      final stream = transferFile(
        transferId: item.id,
        direction: item.direction,
        localPath: item.localPath,
        remotePath: item.remotePath,
      );

      final sub = stream.listen(
        (progress) => _updateProgress(item.id, progress),
        onError: (err) => _handleError(item.id, err.toString()),
      );

      _subscriptions[item.id] = sub;
    } catch (e) {
      _handleError(item.id, e.toString());
    }
  }

  void _updateProgress(String id, TransferProgress progress) {
    TransferItem? matched;
    final updated = state.transfers.map((t) {
      if (t.id == id) {
        final next = t.copyWith(progress: progress);
        matched = next;
        return next;
      }
      return t;
    }).toList();

    state = TransferState(transfers: updated);

    final isUpload = matched?.direction == TransferDirection.localToRemote;
    final verb = isUpload ? 'SFTP Upload' : 'SFTP Download';

    if (progress.isComplete) {
      _subscriptions[id]?.cancel();
      _subscriptions.remove(id);

      final hasErr = progress.error.isNotEmpty;
      TransferNotificationService.finishJob(
        id: id,
        finishTitle: hasErr
            ? '$verb Failed: ${progress.fileName}'
            : '$verb Complete: ${progress.fileName}',
        finishBody: hasErr
            ? progress.error
            : '${Formatters.formatBytes(progress.totalBytes.toInt())} transferred',
        isError: hasErr,
      );
    } else {
      final pct = progress.percentage.round().clamp(0, 100);
      final speed = Formatters.formatSpeed(progress.speedBytesPerSec);
      TransferNotificationService.updateJob(
        id: id,
        title: '$verb: ${progress.fileName} ($pct%)',
        body:
            '${Formatters.formatBytes(progress.transferredBytes.toInt())} / ${Formatters.formatBytes(progress.totalBytes.toInt())} • $speed',
        progress: pct,
      );
    }
  }

  void _handleError(String id, String error) {
    String fileName = id;
    TransferDirection direction = TransferDirection.localToRemote;
    final updated = state.transfers.map((t) {
      if (t.id == id) {
        fileName = t.fileName;
        direction = t.direction;
        final currentProg = t.progress;
        final newProg = TransferProgress(
          transferId: id,
          fileName: t.fileName,
          totalBytes: currentProg?.totalBytes ?? BigInt.zero,
          transferredBytes: currentProg?.transferredBytes ?? BigInt.zero,
          percentage: currentProg?.percentage ?? 0.0,
          speedBytesPerSec: 0.0,
          etaSeconds: 0.0,
          isComplete: true,
          error: error,
        );
        return t.copyWith(progress: newProg);
      }
      return t;
    }).toList();

    state = TransferState(transfers: updated);
    _subscriptions[id]?.cancel();
    _subscriptions.remove(id);

    final verb = direction == TransferDirection.localToRemote
        ? 'SFTP Upload'
        : 'SFTP Download';
    TransferNotificationService.finishJob(
      id: id,
      finishTitle: '$verb Failed: $fileName',
      finishBody: error,
      isError: true,
    );
  }

  Future<void> cancel(String id) async {
    await cancelTransfer(transferId: id);

    String fileName = id;
    final updated = state.transfers.map((t) {
      if (t.id == id) {
        fileName = t.fileName;
        return t.copyWith(isCancelled: true);
      }
      return t;
    }).toList();

    state = TransferState(transfers: updated);
    _subscriptions[id]?.cancel();
    _subscriptions.remove(id);

    await TransferNotificationService.finishJob(
      id: id,
      finishTitle: 'Transfer Cancelled',
      finishBody: fileName,
      isError: false,
    );
  }

  void clearCompleted() {
    final active = state.transfers.where((t) {
      if (t.isCancelled) return false;
      if (t.progress == null) return true;
      return !t.progress!.isComplete;
    }).toList();

    state = TransferState(transfers: active);
  }

  @override
  void dispose() {
    for (final sub in _subscriptions.values) {
      sub.cancel();
    }
    super.dispose();
  }
}

final transferProvider =
    StateNotifierProvider<TransferNotifier, TransferState>((ref) {
  return TransferNotifier();
});

