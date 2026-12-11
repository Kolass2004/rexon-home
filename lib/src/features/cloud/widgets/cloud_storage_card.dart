import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';

class CloudStorageCard extends StatelessWidget {
  final CloudState state;
  final VoidCallback? onUpload;

  const CloudStorageCard({
    super.key,
    required this.state,
    this.onUpload,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final summary = state.summary;
    final usedBytes = summary?.userBytes ?? state.totalBytes;
    final fileCount = summary?.userFiles ?? state.totalCount;
    final quotaBytes = summary?.quotaBytes ?? 0;
    final publicCount =
        summary?.userPublic ?? state.files.where((f) => f.isPublic).length;
    final privateCount =
        summary?.userPrivate ?? state.files.where((f) => !f.isPublic).length;

    final ratio = quotaBytes > 0
        ? ((summary?.bucketBytes ?? usedBytes) / quotaBytes).clamp(0.0, 1.0)
        : 0.0;

    return OneUiCard(
      radius: 26,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: rx.surface.withValues(alpha: isDark ? 0.55 : 0.8),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.storage_rounded, size: 24, color: rx.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Formatters.formatBytes(usedBytes),
                      style: AppTheme.headerStyle(
                        fontSize: 25,
                        color: rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      quotaBytes > 0
                          ? 'R2 Bucket • ${(ratio * 100).toStringAsFixed(0)}% used'
                          : 'Cloudflare R2 Storage',
                      style: TextStyle(fontSize: 12, color: rx.textSecondary),
                    ),
                  ],
                ),
              ),
              if (onUpload != null)
                ElevatedButton.icon(
                  onPressed: onUpload,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    minimumSize: const Size(0, 40),
                  ),
                  icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                  label: const Text('Upload', style: TextStyle(fontSize: 13)),
                ),
            ],
          ),
          if (quotaBytes > 0) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.02, 1.0),
                minHeight: 6,
                backgroundColor: rx.surface.withValues(alpha: 0.45),
                color: rx.accent,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _CloudStatPill(
                  label: 'Files',
                  value: '$fileCount',
                  dotColor: rx.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CloudStatPill(
                  label: 'Public',
                  value: '$publicCount',
                  dotColor: rx.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CloudStatPill(
                  label: 'Private',
                  value: '$privateCount',
                  dotColor: rx.warning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CloudStatPill extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;

  const _CloudStatPill({
    required this.label,
    required this.value,
    required this.dotColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: rx.surface.withValues(alpha: isDark ? 0.56 : 0.78),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: rx.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: rx.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
