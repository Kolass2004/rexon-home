import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/status/providers/status_provider.dart';
import 'package:rexon_home/src/features/status/widgets/service_status_card.dart';
import 'package:rexon_home/src/features/status/widgets/system_metrics_grid.dart';
import 'package:rexon_home/src/features/status/widgets/telemetry_chart.dart';

class StatusScreen extends ConsumerWidget {
  final void Function(String host, String label)? onOpenSftpForHost;

  const StatusScreen({super.key, this.onOpenSftpForHost});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusState = ref.watch(statusProvider);
    final settings = ref.watch(settingsProvider);
    final rx = context.rx;
    final data = statusState.data;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Server care',
              style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
            ),
            Text(
              settings.statusPollSeconds > 0
                  ? 'Live polling every ${settings.statusPollSeconds}s'
                  : 'Polling paused',
              style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: settings.statusPollSeconds > 0
                ? 'Pause polling'
                : 'Resume polling',
            icon: Icon(
              settings.statusPollSeconds > 0
                  ? Icons.pause_circle_outline_rounded
                  : Icons.play_circle_outline_rounded,
              color: settings.statusPollSeconds > 0
                  ? rx.accent
                  : rx.textMuted,
            ),
            onPressed: () {
              ref
                  .read(settingsProvider.notifier)
                  .setStatusPollSeconds(settings.statusPollSeconds > 0 ? 0 : 2);
            },
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: statusState.isLoading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: rx.accent,
                    ),
                  )
                : Icon(Icons.refresh_rounded, color: rx.textPrimary),
            onPressed: () => ref.read(statusProvider.notifier).fetchStatus(),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(statusProvider.notifier).fetchStatus(),
        color: rx.accent,
        backgroundColor: rx.surface,
        child: _buildBody(context, statusState, data),
      ),
    );
  }

  Widget _buildBody(
      BuildContext context, StatusState statusState, dynamic data) {
    final rx = context.rx;
    final isDark = context.isDark;

    if (statusState.isLoading && data == null && statusState.error == null) {
      return Center(
        child: CircularProgressIndicator(color: rx.accent),
      );
    }

    if (statusState.error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 36),
          OneUiCard(
            radius: 26,
            border: BorderSide(color: rx.danger.withValues(alpha: 0.45)),
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: rx.danger.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.engineering_rounded,
                      size: 30, color: rx.danger),
                ),
                const SizedBox(height: 16),
                Text(
                  'Server Down for Maintenance',
                  textAlign: TextAlign.center,
                  style: AppTheme.headerStyle(
                    fontSize: 20,
                    color: rx.danger,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  statusState.error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: rx.textSecondary,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
                if (statusState.lastRefreshed != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Last healthy response: ${Formatters.formatClockTime(statusState.lastRefreshed!)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: rx.textMuted, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 20),
                Consumer(
                  builder: (_, ref, _) => ElevatedButton.icon(
                    onPressed: statusState.isLoading
                        ? null
                        : () => ref.read(statusProvider.notifier).fetchStatus(),
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Retry connection'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final payload = statusState.data!;
    final isAllGood =
        payload.offlineCount == 0 && payload.status == 'available';
    final isMajor = payload.services.isNotEmpty &&
        payload.offlineCount == payload.services.length;
    final bannerColor = isAllGood
        ? rx.success
        : isMajor
            ? rx.danger
            : rx.warning;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        // Samsung Device Care Hero Card
        OneUiCard(
          radius: 26,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
          ),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: bannerColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isAllGood
                      ? Icons.verified_rounded
                      : isMajor
                          ? Icons.error_outline_rounded
                          : Icons.warning_amber_rounded,
                  size: 28,
                  color: bannerColor,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payload.globalLabel,
                      style: AppTheme.headerStyle(
                        fontSize: 18,
                        color: rx.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      statusState.lastRefreshed != null
                          ? 'Updated ${Formatters.formatClockTime(statusState.lastRefreshed!)}'
                          : 'System online',
                      style: TextStyle(fontSize: 12, color: rx.textSecondary),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: rx.surface.withValues(alpha: isDark ? 0.6 : 0.85),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${payload.availableCount}/${payload.serviceCount} up',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: bannerColor,
                  ),
                ),
              ),
            ],
          ),
        ),

        if (payload.system != null) ...[
          const SizedBox(height: 16),
          SystemMetricsGrid(system: payload.system!),
          const SizedBox(height: 14),
          TelemetryChartCard(
            history: statusState.history,
            diskPercent: payload.system!.disk?.percent ?? 0,
          ),
        ],

        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Icon(Icons.dns_outlined, size: 16, color: rx.accent),
              const SizedBox(width: 8),
              Text(
                'Services',
                style: AppTheme.headerStyle(
                  fontSize: 16,
                  color: rx.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                '${payload.serviceCount} monitored',
                style: TextStyle(fontSize: 12, color: rx.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (final service in payload.services)
          ServiceStatusCard(
            service: service,
            onQuickSftp: service.isSshService && onOpenSftpForHost != null
                ? () => onOpenSftpForHost!(service.key, service.description)
                : null,
          ),
      ],
    );
  }
}
