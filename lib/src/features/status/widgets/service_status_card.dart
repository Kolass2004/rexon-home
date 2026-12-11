import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';
import 'package:url_launcher/url_launcher.dart';

class ServiceStatusCard extends StatefulWidget {
  final ServiceStatusInfo service;
  final VoidCallback? onQuickSftp;

  const ServiceStatusCard({
    super.key,
    required this.service,
    this.onQuickSftp,
  });

  @override
  State<ServiceStatusCard> createState() => _ServiceStatusCardState();
}

class _ServiceStatusCardState extends State<ServiceStatusCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final s = widget.service;
    final statusColor = s.isOperational
        ? rx.success
        : s.isDegraded
            ? rx.warning
            : rx.danger;
    final hasReason = !s.isOperational && (s.reason?.isNotEmpty ?? false);

    final endpointText =
        s.serviceName ?? (s.origin != null ? s.origin!.address : s.key);
    final publicUrl = s.publicInfo?.url;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OneUiCard(
        radius: 22,
        border: s.isOperational
            ? null
            : BorderSide(color: statusColor.withValues(alpha: 0.5)),
        onTap: hasReason
            ? () => setState(() => _expanded = !_expanded)
            : (publicUrl != null && publicUrl.isNotEmpty
                ? () => launchUrl(
                      Uri.parse(publicUrl),
                      mode: LaunchMode.externalApplication,
                    )
                : null),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s.description,
                    style: AppTheme.headerStyle(
                      fontSize: 15,
                      color: rx.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                if (s.isSshService && widget.onQuickSftp != null) ...[
                  OutlinedButton(
                    onPressed: widget.onQuickSftp,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('SFTP', style: TextStyle(fontSize: 11.5)),
                  ),
                  const SizedBox(width: 8),
                ],
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    s.isOperational ? 'Online' : s.status,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const SizedBox(width: 19),
                Expanded(
                  child: Text(
                    publicUrl != null && publicUrl.isNotEmpty
                        ? '$endpointText • ${publicUrl.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/$'), '')}'
                        : endpointText,
                    style: TextStyle(fontSize: 12, color: rx.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (publicUrl != null && publicUrl.isNotEmpty)
                  Icon(
                    Icons.north_east_rounded,
                    size: 15,
                    color: rx.accent,
                  ),
              ],
            ),
            if (_expanded && hasReason) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: rx.card,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  s.reason!,
                  style: TextStyle(fontSize: 12, color: rx.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
