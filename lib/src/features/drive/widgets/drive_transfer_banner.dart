import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/drive/providers/drive_provider.dart';

/// Shared One UI progress banner used across Drive and Rexon Cloud uploads/downloads.
class OneUiTransferBanner extends StatelessWidget {
  final String label;
  final double? progress;
  final int bytesSent;
  final int bytesTotal;
  final Color accentColor;
  final bool embedded;

  const OneUiTransferBanner({
    super.key,
    required this.label,
    required this.progress,
    required this.bytesSent,
    required this.bytesTotal,
    required this.accentColor,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final pct =
        progress != null ? (progress! * 100).clamp(0, 100).round() : null;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: accentColor,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: rx.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (pct != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$pct%',
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (bytesTotal > 0) ...[
          const SizedBox(height: 4),
          Text(
            '${Formatters.formatBytes(bytesSent)} / ${Formatters.formatBytes(bytesTotal)}',
            style: TextStyle(
              fontFamily: AppTheme.monoFont,
              fontSize: 11,
              color: rx.textMuted,
            ),
          ),
        ],
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: rx.border,
            valueColor: AlwaysStoppedAnimation(accentColor),
          ),
        ),
      ],
    );

    if (embedded) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: rx.card,
          borderRadius: BorderRadius.circular(16),
        ),
        child: content,
      );
    }

    return OneUiCard(
      radius: 18,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: content,
    );
  }
}

/// Google Drive wrapper for [OneUiTransferBanner].
class DriveTransferBanner extends StatelessWidget {
  final DriveState drive;
  final bool embedded;

  const DriveTransferBanner({
    super.key,
    required this.drive,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    return OneUiTransferBanner(
      label: drive.transferLabel ?? 'Transferring...',
      progress: drive.transferProgress,
      bytesSent: drive.transferBytesSent,
      bytesTotal: drive.transferBytesTotal,
      accentColor: const Color(0xFF0F9D58),
      embedded: embedded,
    );
  }
}
