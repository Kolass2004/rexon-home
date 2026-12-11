import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';
import 'package:rexon_home/src/rust/api/transfer.dart';

class TransferManagerSheet extends ConsumerWidget {
  const TransferManagerSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(transferProvider);
    final rx = context.rx;

    return Container(
      height: MediaQuery.of(context).size.height * 0.78,
      decoration: BoxDecoration(
        color: rx.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: rx.border)),
      ),
      child: Column(
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: rx.textMuted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: rx.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.swap_vert_rounded,
                      color: rx.accent, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Transfer manager',
                    style: AppTheme.headerStyle(
                      fontSize: 18,
                      color: rx.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (state.transfers
                    .any((t) => t.progress?.isComplete == true || t.isCancelled))
                  IconButton(
                    tooltip: 'Clear finished',
                    icon: Icon(Icons.clear_all_rounded,
                        color: rx.accent, size: 22),
                    onPressed: () =>
                        ref.read(transferProvider.notifier).clearCompleted(),
                  ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: rx.textSecondary),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: rx.border),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: rx.card,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_rounded, color: rx.accent, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      'Speed: ${Formatters.formatSpeed(state.totalSpeedBytesPerSec)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: rx.textPrimary,
                      ),
                    ),
                  ],
                ),
                Text(
                  '${state.activeCount} active',
                  style: TextStyle(color: rx.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          Expanded(
            child: state.transfers.isEmpty
                ? Center(
                    child: Text(
                      'No active or recent file transfers',
                      style: TextStyle(color: rx.textMuted),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: state.transfers.length,
                    itemBuilder: (context, index) {
                      final item = state.transfers[index];
                      final prog = item.progress;
                      final isUpload =
                          item.direction == TransferDirection.localToRemote;
                      final isError = prog != null && prog.error.isNotEmpty;
                      final isDone = prog != null && prog.isComplete && !isError;
                      final accent = isUpload ? rx.accent : rx.info;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: OneUiCard(
                          radius: 20,
                          color: rx.card,
                          border: isError
                              ? BorderSide(
                                  color: rx.danger.withValues(alpha: 0.45))
                              : isDone
                                  ? BorderSide(
                                      color: rx.success.withValues(alpha: 0.35))
                                  : null,
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 38,
                                    height: 38,
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      isUpload
                                          ? Icons.upload_rounded
                                          : Icons.download_rounded,
                                      color: accent,
                                      size: 19,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.fileName,
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: rx.textPrimary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isError
                                              ? 'Error: ${prog.error}'
                                              : item.isCancelled
                                                  ? 'Cancelled'
                                                  : isDone
                                                      ? 'Completed • ${Formatters.formatBytes(prog.totalBytes.toInt())}'
                                                      : '${Formatters.formatBytes(prog?.transferredBytes.toInt() ?? 0)} of ${Formatters.formatBytes(prog?.totalBytes.toInt() ?? 0)} • ${Formatters.formatSpeed(prog?.speedBytesPerSec ?? 0)}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isError
                                                ? rx.danger
                                                : item.isCancelled
                                                    ? rx.warning
                                                    : isDone
                                                        ? rx.success
                                                        : rx.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (!isDone && !isError && !item.isCancelled)
                                    IconButton(
                                      icon: Icon(Icons.cancel_rounded,
                                          color: rx.danger, size: 20),
                                      onPressed: () => ref
                                          .read(transferProvider.notifier)
                                          .cancel(item.id),
                                    ),
                                ],
                              ),
                              if (!isDone && !isError && !item.isCancelled) ...[
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: (prog?.percentage ?? 0.0) / 100.0,
                                    backgroundColor: rx.surface,
                                    color: accent,
                                    minHeight: 6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      '${(prog?.percentage ?? 0.0).toStringAsFixed(1)}%',
                                      style: TextStyle(
                                          fontSize: 11.5, color: rx.textMuted),
                                    ),
                                    Text(
                                      'ETA: ${Formatters.formatEta(prog?.etaSeconds ?? 0)}',
                                      style: TextStyle(
                                          fontSize: 11.5, color: rx.textMuted),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
