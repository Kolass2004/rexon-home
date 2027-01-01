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
        title: Text(
          'Server care',
          style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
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
        child: _buildBody(context, ref, statusState, settings, data),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    StatusState statusState,
    AppSettings settings,
    dynamic data,
  ) {
    final rx = context.rx;
    final isDark = context.isDark;

    if (statusState.isLoading && data == null && statusState.error == null) {
      return Center(
        child: CircularProgressIndicator(color: rx.accent),
      );
    }

    if (statusState.error != null) {
      return _MaintenanceView(
        statusState: statusState,
        settings: settings,
        onRetry: () => ref.read(statusProvider.notifier).fetchStatus(),
        onTogglePolling: () {
          ref
              .read(settingsProvider.notifier)
              .setStatusPollSeconds(settings.statusPollSeconds > 0 ? 0 : 2);
        },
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

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(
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
                            style:
                                TextStyle(fontSize: 12, color: rx.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color:
                            rx.surface.withValues(alpha: isDark ? 0.6 : 0.85),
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
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          sliver: SliverList.builder(
            itemCount: payload.services.length,
            itemBuilder: (context, index) {
              final service = payload.services[index];
              return ServiceStatusCard(
                service: service,
                onQuickSftp: service.isSshService && onOpenSftpForHost != null
                    ? () => onOpenSftpForHost!(service.key, service.description)
                    : null,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MaintenanceView extends StatelessWidget {
  final StatusState statusState;
  final AppSettings settings;
  final VoidCallback onRetry;
  final VoidCallback onTogglePolling;

  const _MaintenanceView({
    required this.statusState,
    required this.settings,
    required this.onRetry,
    required this.onTogglePolling,
  });

  String _friendlyErrorSummary(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('500') ||
        lower.contains('502') ||
        lower.contains('503') ||
        lower.contains('504')) {
      return 'The API gateway or backend service returned a temporary server error.';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'The server took too long to respond. It may be restarting or under heavy load.';
    }
    if (lower.contains('socket') ||
        lower.contains('connection') ||
        lower.contains('host lookup')) {
      return 'Unable to reach the server host. Check your network or server tunnel.';
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;
    final statusUri = Uri.tryParse(settings.normalizedStatusUrl);
    final hostLabel =
        (statusUri?.host.isNotEmpty == true) ? statusUri!.host : settings.normalizedStatusUrl;
    final rawError = statusState.error ?? 'Service temporarily unavailable';
    final pollLabel = settings.statusPollSeconds > 0
        ? 'Every ${settings.statusPollSeconds}s'
        : 'Paused';
    final lastSeenLabel = statusState.lastRefreshed != null
        ? Formatters.formatClockTime(statusState.lastRefreshed!)
        : 'Not reached yet';

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      children: [
        // Warm One UI Device Care Maintenance Hero Card
        OneUiCard(
          radius: 28,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    const Color(0xFF2B1C1E),
                    const Color(0xFF221A20),
                    rx.surface,
                  ]
                : [
                    const Color(0xFFFFF1F0),
                    const Color(0xFFFFF6ED),
                    rx.surface,
                  ],
          ),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: rx.warning.withValues(alpha: isDark ? 0.18 : 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Icons.engineering_rounded,
                      size: 28,
                      color: rx.warning,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: rx.danger.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: rx.danger,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Maintenance',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: rx.danger,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                'Server down for maintenance',
                style: AppTheme.headerStyle(
                  fontSize: 22,
                  color: rx.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _friendlyErrorSummary(rawError),
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: rx.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: statusState.isLoading ? null : onRetry,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    shape: const StadiumBorder(),
                  ),
                  icon: statusState.isLoading
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: rx.onAccent,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    statusState.isLoading ? 'Checking server...' : 'Check again',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Grouped One UI Diagnostics Card
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text(
            'Diagnostics',
            style: TextStyle(
              fontFamily: AppTheme.headerFont,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: rx.accent,
            ),
          ),
        ),
        OneUiCard(
          radius: 26,
          child: Column(
            children: [
              _MaintenanceInfoRow(
                icon: Icons.dns_outlined,
                iconColor: rx.accent,
                title: 'Target host',
                value: hostLabel,
              ),
              Divider(height: 1, indent: 56, endIndent: 18, color: rx.border),
              _MaintenanceInfoRow(
                icon: Icons.schedule_rounded,
                iconColor: rx.textSecondary,
                title: 'Last healthy response',
                value: lastSeenLabel,
              ),
              Divider(height: 1, indent: 56, endIndent: 18, color: rx.border),
              InkWell(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(26),
                ),
                onTap: onTogglePolling,
                child: _MaintenanceInfoRow(
                  icon: settings.statusPollSeconds > 0
                      ? Icons.autorenew_rounded
                      : Icons.pause_circle_outline_rounded,
                  iconColor: settings.statusPollSeconds > 0
                      ? rx.success
                      : rx.textMuted,
                  title: 'Auto-reconnect polling',
                  value: pollLabel,
                  trailingChevron: true,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Clean technical detail card
        OneUiCard(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 17,
                color: rx.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  rawError,
                  style: TextStyle(
                    fontFamily: AppTheme.monoFont,
                    fontSize: 11.5,
                    height: 1.45,
                    color: rx.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MaintenanceInfoRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String value;
  final bool trailingChevron;

  const _MaintenanceInfoRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    this.trailingChevron = false,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: rx.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: rx.textPrimary,
              ),
            ),
          ),
          if (trailingChevron) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: rx.textMuted),
          ],
        ],
      ),
    );
  }
}
