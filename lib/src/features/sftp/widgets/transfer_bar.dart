import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/sftp/providers/transfer_provider.dart';

class TransferBar extends ConsumerWidget {
  final VoidCallback onTap;

  const TransferBar({super.key, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(transferProvider);
    if (state.transfers.isEmpty) return const SizedBox.shrink();

    final rx = context.rx;
    final activeCount = state.activeCount;
    final totalSpeed = Formatters.formatSpeed(state.totalSpeedBytesPerSec);
    final tint = activeCount > 0 ? rx.accent : rx.success;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: OneUiCard(
        radius: 20,
        onTap: onTap,
        color: rx.surface,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                activeCount > 0
                    ? Icons.sync_rounded
                    : Icons.check_circle_rounded,
                color: tint,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    activeCount > 0
                        ? 'Transferring $activeCount file(s) • $totalSpeed'
                        : 'All transfers finished',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: rx.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${state.transfers.length} transfer(s) in queue',
                    style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.keyboard_arrow_up_rounded, color: rx.textSecondary),
          ],
        ),
      ),
    );
  }
}
