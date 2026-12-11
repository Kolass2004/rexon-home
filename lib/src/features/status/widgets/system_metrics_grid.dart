import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';

class SystemMetricsGrid extends StatelessWidget {
  final SystemTelemetry system;

  const SystemMetricsGrid({super.key, required this.system});

  String _compactUptime(String raw) {
    final parts = raw.trim().split(RegExp(r'\s+'));
    if (parts.length > 3) {
      return parts.take(3).join(' ');
    }
    return raw;
  }

  Color _levelColor(RexonColors rx, double value, double warnAt, double dangerAt) {
    if (value >= dangerAt) return rx.danger;
    if (value >= warnAt) return rx.warning;
    return rx.success;
  }

  Color? _tempColor(RexonColors rx, String raw) {
    final m = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw);
    final c = m != null ? double.tryParse(m.group(0)!) : null;
    if (c == null) return null;
    return _levelColor(rx, c, 65, 75);
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final cpuPct = system.cpuPercent;
    final ramPct = system.ram?.percent ?? 0;
    final diskPct = system.disk?.percent ?? 0;

    final cpuColor = _levelColor(rx, cpuPct, 65, 85);
    final ramColor = _levelColor(rx, ramPct, 75, 90);
    final diskColor = _levelColor(rx, diskPct, 75, 90);
    final powerColor = system.acOnline
        ? rx.success
        : ((system.batteryPercent ?? 100) < 20 ? rx.danger : rx.warning);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (system.uptime.isNotEmpty)
              _VitalChip(
                icon: Icons.schedule_rounded,
                text: _compactUptime(system.uptime),
              ),
            if (system.cpuTemp != null || system.temperature != null) ...[
              () {
                final raw = system.cpuTemp ?? system.temperature!;
                return _VitalChip(
                  icon: Icons.thermostat_rounded,
                  text: 'CPU $raw',
                  accentColor: _tempColor(rx, raw),
                );
              }(),
            ],
            if (system.gpuTemp != null)
              _VitalChip(
                icon: Icons.memory_rounded,
                text: 'GPU ${system.gpuTemp!}',
                accentColor: _tempColor(rx, system.gpuTemp!),
              ),
          ],
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.50,
          children: [
            _MetricCard(
              icon: Icons.memory_rounded,
              title: 'CPU',
              tag: '${cpuPct.round()}%',
              primaryValue: system.cpuUsageRaw,
              secondaryValue: '',
              progress: cpuPct / 100,
              statusColor: cpuColor,
            ),
            _MetricCard(
              icon: Icons.layers_rounded,
              title: 'Memory',
              tag: '${ramPct.round()}%',
              primaryValue: system.ram?.used ?? '0G',
              secondaryValue: '/ ${system.ram?.total ?? '0G'}',
              progress: ramPct / 100,
              statusColor: ramColor,
            ),
            _MetricCard(
              icon: Icons.storage_rounded,
              title: 'Storage',
              tag: '${diskPct.round()}%',
              primaryValue: system.disk?.used ?? '0G',
              secondaryValue: '/ ${system.disk?.total ?? '0G'}',
              progress: diskPct / 100,
              statusColor: diskColor,
            ),
            _MetricCard(
              icon: system.acOnline
                  ? Icons.bolt_rounded
                  : Icons.battery_std_rounded,
              title: 'Power',
              tag: system.acOnline ? 'AC' : 'BAT',
              primaryValue: system.batteryPercent != null
                  ? '${system.batteryPercent}%'
                  : (system.acOnline ? 'AC' : 'BAT'),
              secondaryValue: system.acOnline ? 'Plugged' : 'Battery',
              progress: (system.batteryPercent ?? 100) / 100,
              statusColor: powerColor,
            ),
          ],
        ),
      ],
    );
  }
}

class _VitalChip extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? accentColor;

  const _VitalChip({
    required this.icon,
    required this.text,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final color = accentColor;
    final isDanger = color == rx.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: isDanger ? rx.danger.withValues(alpha: 0.12) : rx.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color != null ? color.withValues(alpha: 0.45) : rx.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color ?? rx.textSecondary),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: color != null ? FontWeight.w700 : FontWeight.w500,
              color: color ?? rx.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String tag;
  final String primaryValue;
  final String secondaryValue;
  final double progress;
  final Color statusColor;

  const _MetricCard({
    required this.icon,
    required this.title,
    required this.tag,
    required this.primaryValue,
    required this.secondaryValue,
    required this.progress,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      radius: 22,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: rx.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  tag,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: RichText(
              maxLines: 1,
              text: TextSpan(
                children: [
                  TextSpan(
                    text: primaryValue,
                    style: TextStyle(
                      fontFamily: AppTheme.headerFont,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  if (secondaryValue.isNotEmpty)
                    TextSpan(
                      text: ' $secondaryValue',
                      style: TextStyle(
                        fontFamily: AppTheme.bodyFont,
                        fontSize: 12,
                        color: rx.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.clamp(0.02, 1.0),
              minHeight: 5,
              backgroundColor: rx.card,
              color: statusColor,
            ),
          ),
        ],
      ),
    );
  }
}
