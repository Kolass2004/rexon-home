import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:url_launcher/url_launcher.dart';

Color eventAccentColor(BuildContext context, CalendarEventItem ev) {
  final rx = context.rx;
  if (ev.colorValue != null) {
    final raw = Color(ev.colorValue!);
    final hsl = HSLColor.fromColor(raw);
    final adjustedLightness = context.isDark
        ? hsl.lightness.clamp(0.60, 0.82)
        : hsl.lightness.clamp(0.26, 0.42);
    return hsl.withLightness(adjustedLightness).toColor();
  }
  return switch (ev.lifecycleAt(DateTime.now())) {
    EventLifecycle.ongoing => rx.success,
    EventLifecycle.upcoming => rx.accent,
    EventLifecycle.ended => rx.textSecondary,
    EventLifecycle.allDay => rx.info,
  };
}

({String label, Color color}) eventBadgeStyle(
  BuildContext context,
  CalendarEventItem ev,
  DateTime now,
) {
  final rx = context.rx;
  return switch (ev.lifecycleAt(now)) {
    EventLifecycle.ongoing => (label: 'Ongoing', color: rx.success),
    EventLifecycle.upcoming => (label: 'Upcoming', color: rx.warning),
    EventLifecycle.ended => (label: 'Ended', color: rx.textSecondary),
    EventLifecycle.allDay => (label: 'All day', color: rx.info),
  };
}

String formatEventRange(CalendarEventItem ev) {
  if (ev.isAllDay) return 'All day';
  final s = ev.start;
  final e = ev.end;
  if (s == null) return '';
  if (e == null) return DateFormat('HH:mm').format(s);
  return '${DateFormat('HH:mm').format(s)} – ${DateFormat('HH:mm').format(e)}';
}

String? formatEventDuration(CalendarEventItem ev) {
  if (ev.isAllDay || ev.start == null || ev.end == null) return null;
  final mins = ev.end!.difference(ev.start!).inMinutes;
  if (mins <= 0) return null;
  final h = mins ~/ 60;
  final m = mins % 60;
  if (h > 0 && m > 0) return '${h}h ${m}m';
  if (h > 0) return '${h}h';
  return '${m}m';
}

Future<void> openCreateEventInGoogleCalendar(DateTime day) async {
  String p2(int v) => v.toString().padLeft(2, '0');
  final start = '${day.year}${p2(day.month)}${p2(day.day)}';
  final next = day.add(const Duration(days: 1));
  final end = '${next.year}${p2(next.month)}${p2(next.day)}';
  final uri = Uri.parse(
    'https://calendar.google.com/calendar/render?action=TEMPLATE&dates=$start/$end',
  );
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

void showCalendarEventDetailSheet(
  BuildContext context,
  CalendarEventItem ev,
) {
  final badge = eventBadgeStyle(context, ev, DateTime.now());
  final dateText = ev.start != null
      ? DateFormat('EEEE, MMM d, yyyy').format(ev.start!)
      : 'Today';
  final timeText = formatEventRange(ev);
  final duration = formatEventDuration(ev);
  final fullSchedule = duration != null
      ? '$dateText • $timeText ($duration)'
      : '$dateText • $timeText';

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final rx = ctx.rx;
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      ev.title,
                      style: TextStyle(
                        fontFamily: AppTheme.headerFont,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: rx.textPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OneUiPillBadge(label: badge.label, color: badge.color),
                ],
              ),
              const SizedBox(height: 16),
              DetailInfoRow(
                icon: Icons.schedule_rounded,
                text: fullSchedule,
              ),
              if (ev.calendarName != null &&
                  ev.calendarName!.trim().isNotEmpty)
                DetailInfoRow(
                  icon: Icons.calendar_today_rounded,
                  text: ev.calendarName!.trim(),
                ),
              if (ev.location != null && ev.location!.trim().isNotEmpty)
                DetailInfoRow(
                  icon: Icons.place_outlined,
                  text: ev.location!.trim(),
                  onTap: () => launchUrl(
                    Uri.parse(
                      'https://maps.google.com/?q=${Uri.encodeComponent(ev.location!.trim())}',
                    ),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              if (ev.organizer != null && ev.organizer!.trim().isNotEmpty)
                DetailInfoRow(
                  icon: Icons.person_outline_rounded,
                  text: ev.organizer!.trim(),
                ),
              if (ev.description != null &&
                  ev.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: rx.card,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Text(
                    ev.description!.trim(),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: rx.textSecondary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  if (ev.meetLink != null && ev.meetLink!.trim().isNotEmpty)
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => launchUrl(
                          Uri.parse(ev.meetLink!),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.videocam_outlined, size: 18),
                        label: const Text('Join Meet'),
                      ),
                    ),
                  if (ev.meetLink != null &&
                      ev.meetLink!.trim().isNotEmpty &&
                      ev.htmlLink != null &&
                      ev.htmlLink!.isNotEmpty)
                    const SizedBox(width: 10),
                  if (ev.htmlLink != null && ev.htmlLink!.isNotEmpty)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => launchUrl(
                          Uri.parse(ev.htmlLink!),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 17),
                        label: const Text('Open in Calendar'),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class OneUiPillBadge extends StatelessWidget {
  final String label;
  final Color color;

  const OneUiPillBadge({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class DetailInfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  const DetailInfoRow({
    super.key,
    required this.icon,
    required this.text,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final row = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: rx.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                color: onTap != null ? rx.accent : rx.textPrimary,
                decoration:
                    onTap != null ? TextDecoration.underline : TextDecoration.none,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: row,
    );
  }
}

