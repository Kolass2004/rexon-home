import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/calendar_provider.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/widgets/calendar_event_widgets.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  final CalendarViewMode initialView;
  final VoidCallback? onOpenSettings;

  const CalendarScreen({
    super.key,
    this.initialView = CalendarViewMode.monthly,
    this.onOpenSettings,
  });

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final notifier = ref.read(calendarProvider.notifier);
      notifier.setViewMode(widget.initialView);
      notifier.ensureRangeLoaded(ref.read(calendarProvider).selectedDate);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _pickMonthYear(BuildContext context, CalendarState cal) async {
    int pickerYear = cal.focusedMonth.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final rx = ctx.rx;
            return AlertDialog(
              backgroundColor: rx.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => setModalState(() => pickerYear--),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    '$pickerYear',
                    style: TextStyle(
                      fontFamily: AppTheme.headerFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                  ),
                  IconButton(
                    onPressed: () => setModalState(() => pickerYear++),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              content: SizedBox(
                width: 280,
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: 12,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.1,
                  ),
                  itemBuilder: (_, idx) {
                    final m = idx + 1;
                    final isCurrent = pickerYear == cal.focusedMonth.year &&
                        m == cal.focusedMonth.month;
                    final label = DateFormat('MMM').format(DateTime(pickerYear, m));
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(ctx).pop(DateTime(pickerYear, m, 1)),
                      child: Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isCurrent ? rx.accent : rx.card,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: isCurrent ? rx.onAccent : rx.textPrimary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(DateTime.now()),
                  child: const Text('Today'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        );
      },
    );

    if (picked != null && mounted) {
      await ref.read(calendarProvider.notifier).selectDate(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final cal = ref.watch(calendarProvider);
    final auth = ref.watch(googleAuthProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isTodaySelected = _isSameDay(cal.selectedDate, today);

    final headerAnchor = cal.viewMode == CalendarViewMode.monthly
        ? cal.focusedMonth
        : cal.selectedDate;
    final headerTitle = DateFormat('MMMM yyyy').format(headerAnchor);

    return Scaffold(
      backgroundColor: rx.bg,
      appBar: AppBar(
        backgroundColor: rx.bg,
        leading: IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _pickMonthYear(context, cal),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    headerTitle,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.headerFont,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: rx.textSecondary,
                ),
              ],
            ),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => ref.read(calendarProvider.notifier).goToToday(),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isTodaySelected ? rx.card : rx.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Today',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isTodaySelected ? rx.textSecondary : rx.accent,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) {
                  _searchCtrl.clear();
                  ref.read(calendarProvider.notifier).setSearchQuery('');
                }
              });
            },
            icon: Icon(
              _showSearch ? Icons.close_rounded : Icons.search_rounded,
              size: 21,
            ),
            tooltip: _showSearch ? 'Close search' : 'Search events',
          ),
          if (cal.loading)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: rx.accent,
                ),
              ),
            )
          else
            IconButton(
              onPressed: () => ref.read(calendarProvider.notifier).refresh(),
              icon: const Icon(Icons.refresh_rounded, size: 21),
              tooltip: 'Sync calendar',
            ),
        ],
      ),
      floatingActionButton: auth.isSignedIn && auth.hasScopes
          ? FloatingActionButton.extended(
              onPressed: () => openCreateEventInGoogleCalendar(cal.selectedDate),
              backgroundColor: rx.accent,
              foregroundColor: rx.onAccent,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text(
                'New event',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Column(
              children: [
                _ViewModeSegmentedBar(
                  mode: cal.viewMode,
                  onChanged: (m) =>
                      ref.read(calendarProvider.notifier).setViewMode(m),
                ),
                if (_showSearch) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    autofocus: true,
                    onChanged: (val) =>
                        ref.read(calendarProvider.notifier).setSearchQuery(val),
                    decoration: InputDecoration(
                      hintText: 'Search events, locations, organizers...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 19),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                ref
                                    .read(calendarProvider.notifier)
                                    .setSearchQuery('');
                              },
                              icon: const Icon(Icons.clear_rounded, size: 18),
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _buildBody(context, cal, auth, now),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CalendarState cal,
    GoogleAuthState auth,
    DateTime now,
  ) {
    final rx = context.rx;

    if (!auth.isRestoring && (!auth.isSignedIn || !auth.hasScopes)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: OneUiCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: rx.accentSoft,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(
                    Icons.calendar_month_rounded,
                    size: 28,
                    color: rx.accent,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  !auth.isSignedIn
                      ? 'Connect Google Account'
                      : 'Allow Calendar Access',
                  style: TextStyle(
                    fontFamily: AppTheme.headerFont,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  !auth.isSignedIn
                      ? 'Sign in with Google inside Settings to view daily, weekly, and monthly schedules.'
                      : 'Grant read-only Google Calendar access to browse all your events.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13.5, color: rx.textSecondary),
                ),
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: () async {
                    if (!auth.isSignedIn) {
                      if (widget.onOpenSettings != null) {
                        Navigator.of(context).pop();
                        widget.onOpenSettings!();
                      } else {
                        await ref
                            .read(googleAuthProvider.notifier)
                            .signIn();
                        await ref
                            .read(calendarProvider.notifier)
                            .refresh();
                      }
                    } else {
                      await ref
                          .read(googleAuthProvider.notifier)
                          .authorizeCalendarAndMail();
                      await ref
                          .read(calendarProvider.notifier)
                          .refresh();
                    }
                  },
                  icon: Icon(
                    !auth.isSignedIn
                        ? Icons.login_rounded
                        : Icons.verified_user_outlined,
                    size: 18,
                  ),
                  label: Text(
                    !auth.isSignedIn ? 'Sign in with Google' : 'Authorize Calendar',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (cal.searchQuery.trim().isNotEmpty) {
      return _SearchResultsList(
        query: cal.searchQuery.trim(),
        results: cal.searchResults(),
        now: now,
        onJumpToDate: (d) async {
          _searchCtrl.clear();
          ref.read(calendarProvider.notifier).setSearchQuery('');
          setState(() => _showSearch = false);
          await ref.read(calendarProvider.notifier).selectDate(d);
        },
      );
    }

    return switch (cal.viewMode) {
      CalendarViewMode.monthly => _MonthlyCalendarView(
          cal: cal,
          now: now,
          onSelectDate: (d) =>
              ref.read(calendarProvider.notifier).selectDate(d),
          onStepMonth: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
          onRefresh: () => ref.read(calendarProvider.notifier).refresh(),
          onSwitchToDaily: () => ref
              .read(calendarProvider.notifier)
              .setViewMode(CalendarViewMode.daily),
        ),
      CalendarViewMode.weekly => _WeeklyCalendarView(
          cal: cal,
          now: now,
          onSelectDate: (d) =>
              ref.read(calendarProvider.notifier).selectDate(d),
          onStepWeek: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
          onRefresh: () => ref.read(calendarProvider.notifier).refresh(),
          onOpenDayTimeline: (d) async {
            await ref.read(calendarProvider.notifier).selectDate(d);
            ref
                .read(calendarProvider.notifier)
                .setViewMode(CalendarViewMode.daily);
          },
        ),
      CalendarViewMode.daily => _DailyTimelineView(
          cal: cal,
          now: now,
          onSelectDate: (d) =>
              ref.read(calendarProvider.notifier).selectDate(d),
          onStepDay: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
        ),
    };
  }
}

class _ViewModeSegmentedBar extends StatelessWidget {
  final CalendarViewMode mode;
  final ValueChanged<CalendarViewMode> onChanged;

  const _ViewModeSegmentedBar({
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final items = [
      (mode: CalendarViewMode.daily, label: 'Daily', icon: Icons.view_day_outlined),
      (mode: CalendarViewMode.weekly, label: 'Weekly', icon: Icons.view_week_outlined),
      (mode: CalendarViewMode.monthly, label: 'Monthly', icon: Icons.calendar_view_month_rounded),
    ];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: rx.card,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: items.map((item) {
          final active = item.mode == mode;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(item.mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: active ? rx.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: active && !context.isDark
                      ? [
                          BoxShadow(
                            color: rx.shadow,
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      item.icon,
                      size: 15,
                      color: active ? rx.accent : rx.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        color: active ? rx.textPrimary : rx.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// =============================================================================
// Monthly View (One UI Month Grid + Selected Day Agenda)
// =============================================================================

class _MonthlyCalendarView extends StatelessWidget {
  final CalendarState cal;
  final DateTime now;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepMonth;
  final Future<void> Function() onRefresh;
  final VoidCallback onSwitchToDaily;

  const _MonthlyCalendarView({
    required this.cal,
    required this.now,
    required this.onSelectDate,
    required this.onStepMonth,
    required this.onRefresh,
    required this.onSwitchToDaily,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final today = DateTime(now.year, now.month, now.day);
    final monthFirst = DateTime(cal.focusedMonth.year, cal.focusedMonth.month, 1);
    // Sunday-start grid: DateTime.weekday returns Mon=1..Sun=7 -> Sun offset = 0
    final leadingEmpty = monthFirst.weekday % 7;
    final gridStart = monthFirst.subtract(Duration(days: leadingEmpty));
    final daysInMonth =
        DateTime(cal.focusedMonth.year, cal.focusedMonth.month + 1, 0).day;
    final totalCells = ((leadingEmpty + daysInMonth) > 35) ? 42 : 35;

    final selectedEvents = cal.eventsForDate(cal.selectedDate);
    final dayLabel = _sameDay(cal.selectedDate, today)
        ? 'Today • ${DateFormat('EEE, MMM d').format(cal.selectedDate)}'
        : DateFormat('EEEE, MMM d').format(cal.selectedDate);

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: rx.accent,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
        children: [
          if (cal.error != null) ...[
            _ErrorBanner(message: cal.error!),
            const SizedBox(height: 10),
          ],
          GestureDetector(
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v > 250) onStepMonth(-1);
              if (v < -250) onStepMonth(1);
            },
            child: OneUiCard(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => onStepMonth(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            DateFormat('MMMM yyyy').format(cal.focusedMonth),
                            style: TextStyle(
                              fontFamily: AppTheme.headerFont,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => onStepMonth(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
                        .asMap()
                        .entries
                        .map((entry) {
                      final isSun = entry.key == 0;
                      final isSat = entry.key == 6;
                      return Expanded(
                        child: Center(
                          child: Text(
                            entry.value,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isSun
                                  ? rx.danger.withValues(alpha: 0.85)
                                  : (isSat ? rx.info : rx.textMuted),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: totalCells,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 3,
                      mainAxisExtent: 74,
                    ),
                    itemBuilder: (_, idx) {
                      final day = gridStart.add(Duration(days: idx));
                      final inMonth = day.month == cal.focusedMonth.month;
                      final isToday = _sameDay(day, today);
                      final isSelected = _sameDay(day, cal.selectedDate);
                      final dayEvents = cal.eventsForDate(day);
                      final visibleChipCount =
                          dayEvents.length > 2 ? 1 : dayEvents.length;

                      return ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => onSelectDate(day),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? rx.card
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                border: isSelected
                                    ? Border.all(
                                        color: rx.accent.withValues(alpha: 0.45),
                                        width: 1,
                                      )
                                    : null,
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? rx.accent
                                          : (isToday
                                              ? rx.accentSoft
                                              : Colors.transparent),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '${day.day}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: isSelected || isToday
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isSelected
                                            ? rx.onAccent
                                            : (isToday
                                                ? rx.accent
                                                : (inMonth
                                                    ? (day.weekday == DateTime.sunday
                                                        ? rx.danger.withValues(alpha: 0.85)
                                                        : rx.textPrimary)
                                                    : rx.textMuted.withValues(alpha: 0.45))),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  for (var eIdx = 0;
                                      eIdx < visibleChipCount;
                                      eIdx++)
                                    _MonthEventChip(
                                      event: dayEvents[eIdx],
                                      inMonth: inMonth,
                                    ),
                                  if (dayEvents.length > 2)
                                    Container(
                                      width: double.infinity,
                                      height: 14,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: rx.accentSoft,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        '+${dayEvents.length - 1} more',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w700,
                                          color: rx.accent,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  dayLabel,
                  style: TextStyle(
                    fontFamily: AppTheme.headerFont,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: rx.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onSwitchToDaily,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  visualDensity: VisualDensity.compact,
                ),
                icon: Icon(Icons.schedule_rounded, size: 15, color: rx.accent),
                label: Text(
                  'Timeline',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: rx.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (selectedEvents.isEmpty)
            OneUiCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: Row(
                children: [
                  Icon(Icons.event_available_rounded,
                      size: 22, color: rx.textMuted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No events scheduled for ${DateFormat('MMM d').format(cal.selectedDate)}.',
                      style: TextStyle(fontSize: 13, color: rx.textSecondary),
                    ),
                  ),
                ],
              ),
            )
          else
            OneUiCard(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (var i = 0; i < selectedEvents.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 18,
                        endIndent: 18,
                        color: rx.border,
                      ),
                    _CalendarAgendaRow(
                      event: selectedEvents[i],
                      now: now,
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// =============================================================================
// Weekly View (7-Day Strip + Day-by-Day Schedule Cards)
// =============================================================================

class _WeeklyCalendarView extends StatelessWidget {
  final CalendarState cal;
  final DateTime now;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final Future<void> Function() onRefresh;
  final ValueChanged<DateTime> onOpenDayTimeline;

  const _WeeklyCalendarView({
    required this.cal,
    required this.now,
    required this.onSelectDate,
    required this.onStepWeek,
    required this.onRefresh,
    required this.onOpenDayTimeline,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final today = DateTime(now.year, now.month, now.day);
    final weekStart = cal.selectedDate
        .subtract(Duration(days: cal.selectedDate.weekday % 7));
    final weekDays =
        List.generate(7, (i) => weekStart.add(Duration(days: i)));
    final weekEnd = weekDays.last;

    final weekRangeLabel = weekStart.month == weekEnd.month
        ? '${DateFormat('MMM d').format(weekStart)} – ${DateFormat('d, yyyy').format(weekEnd)}'
        : '${DateFormat('MMM d').format(weekStart)} – ${DateFormat('MMM d, yyyy').format(weekEnd)}';

    final totalWeekEvents = weekDays.fold<int>(
      0,
      (sum, d) => sum + cal.eventsForDate(d).length,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: GestureDetector(
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v > 250) onStepWeek(-1);
              if (v < -250) onStepWeek(1);
            },
            child: OneUiCard(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: () => onStepWeek(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              weekRangeLabel,
                              style: TextStyle(
                                fontFamily: AppTheme.headerFont,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                            ),
                            Text(
                              '$totalWeekEvents event${totalWeekEvents == 1 ? '' : 's'} this week',
                              style: TextStyle(
                                fontSize: 11,
                                color: rx.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => onStepWeek(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: weekDays.map((day) {
                      final selected = _sameDay(day, cal.selectedDate);
                      final isToday = _sameDay(day, today);
                      final count = cal.eventsForDate(day).length;
                      return Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => onSelectDate(day),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? rx.accent
                                  : (isToday ? rx.accentSoft : Colors.transparent),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  DateFormat('E').format(day).substring(0, 1),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: selected
                                        ? rx.onAccent.withValues(alpha: 0.85)
                                        : (day.weekday == DateTime.sunday
                                            ? rx.danger
                                            : rx.textMuted),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${day.day}',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: selected
                                        ? rx.onAccent
                                        : (isToday ? rx.accent : rx.textPrimary),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: List.generate(
                                    math.min(3, count),
                                    (_) => Container(
                                      width: 4,
                                      height: 4,
                                      margin: const EdgeInsets.symmetric(horizontal: 1),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? rx.onAccent
                                            : rx.accent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            color: rx.accent,
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 92),
              itemCount: weekDays.length,
              itemBuilder: (context, idx) {
                final day = weekDays[idx];
                final dayEvents = cal.eventsForDate(day);
                final selected = _sameDay(day, cal.selectedDate);
                final isToday = _sameDay(day, today);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: OneUiCard(
                    border: selected
                        ? BorderSide(color: rx.accent.withValues(alpha: 0.55), width: 1.2)
                        : null,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => onOpenDayTimeline(day),
                          child: Row(
                            children: [
                              Text(
                                isToday
                                    ? 'Today • ${DateFormat('EEE, MMM d').format(day)}'
                                    : DateFormat('EEEE, MMM d').format(day),
                                style: TextStyle(
                                  fontFamily: AppTheme.headerFont,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: isToday ? rx.accent : rx.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              if (dayEvents.isNotEmpty)
                                OneUiPillBadge(
                                  label:
                                      '${dayEvents.length} event${dayEvents.length == 1 ? '' : 's'}',
                                  color: isToday ? rx.accent : rx.textSecondary,
                                )
                              else
                                Text(
                                  'Free',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: rx.textMuted,
                                  ),
                                ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: rx.textMuted,
                              ),
                            ],
                          ),
                        ),
                        if (dayEvents.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (var i = 0; i < dayEvents.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: rx.border),
                            _CalendarAgendaRow(
                              event: dayEvents[i],
                              now: now,
                              compactPadding: true,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Daily View (Date Strip + All-Day + 24-Hour Continuous Visual Timeline)
// =============================================================================

class _DailyTimelineView extends StatefulWidget {
  final CalendarState cal;
  final DateTime now;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepDay;

  const _DailyTimelineView({
    required this.cal,
    required this.now,
    required this.onSelectDate,
    required this.onStepDay,
  });

  @override
  State<_DailyTimelineView> createState() => _DailyTimelineViewState();
}

class _DailyTimelineViewState extends State<_DailyTimelineView> {
  static const double _hourHeight = 64.0;
  final ScrollController _timelineScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToRelevantHour());
  }

  @override
  void didUpdateWidget(covariant _DailyTimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cal.selectedDate != widget.cal.selectedDate) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToRelevantHour());
    }
  }

  void _scrollToRelevantHour() {
    if (!_timelineScroll.hasClients) return;
    final dayEvents = widget.cal
        .eventsForDate(widget.cal.selectedDate)
        .where((e) => !e.isAllDay && e.start != null)
        .toList();
    final isToday = _sameDay(widget.cal.selectedDate, widget.now);

    double targetHour;
    if (isToday) {
      targetHour = math.max(0, widget.now.hour - 1.5);
    } else if (dayEvents.isNotEmpty) {
      targetHour = math.max(0, dayEvents.first.start!.hour - 1.0);
    } else {
      targetHour = 7.0;
    }

    final offset = (targetHour * _hourHeight).clamp(
      0.0,
      _timelineScroll.position.maxScrollExtent,
    );
    _timelineScroll.animateTo(
      offset,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _timelineScroll.dispose();
    super.dispose();
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final today =
        DateTime(widget.now.year, widget.now.month, widget.now.day);
    final selected = widget.cal.selectedDate;
    final ribbonDays = List.generate(
      7,
      (i) => selected.subtract(const Duration(days: 3)).add(Duration(days: i)),
    );

    final dayEvents = widget.cal.eventsForDate(selected);
    final allDayEvents = dayEvents.where((e) => e.isAllDay).toList();
    final timedEvents = dayEvents.where((e) => !e.isAllDay).toList();
    final positioned = _layoutTimedEvents(timedEvents, selected);
    final isToday = _sameDay(selected, today);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: OneUiCard(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => widget.onStepDay(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            isToday
                                ? 'Today • ${DateFormat('EEEE, MMM d').format(selected)}'
                                : DateFormat('EEEE, MMM d, yyyy').format(selected),
                            style: TextStyle(
                              fontFamily: AppTheme.headerFont,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          Text(
                            dayEvents.isEmpty
                                ? 'Free day'
                                : '${dayEvents.length} scheduled item${dayEvents.length == 1 ? '' : 's'}',
                            style: TextStyle(fontSize: 11, color: rx.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => widget.onStepDay(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: ribbonDays.map((d) {
                    final active = _sameDay(d, selected);
                    final dToday = _sameDay(d, today);
                    final hasEvents = widget.cal.eventsForDate(d).isNotEmpty;
                    return Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => widget.onSelectDate(d),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          decoration: BoxDecoration(
                            color: active
                                ? rx.accent
                                : (dToday ? rx.accentSoft : Colors.transparent),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            children: [
                              Text(
                                DateFormat('E').format(d).substring(0, 3),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: active
                                      ? rx.onAccent.withValues(alpha: 0.85)
                                      : rx.textMuted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${d.day}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? rx.onAccent
                                      : (dToday ? rx.accent : rx.textPrimary),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: hasEvents
                                      ? (active ? rx.onAccent : rx.accent)
                                      : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        if (allDayEvents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: OneUiCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All-day',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: rx.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: allDayEvents.map((ev) {
                      final c = eventAccentColor(context, ev);
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => showCalendarEventDetailSheet(context, ev),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: c.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            ev.title,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: c,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: OneUiCard(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: SingleChildScrollView(
                  controller: _timelineScroll,
                  padding: const EdgeInsets.only(bottom: 72),
                  child: SizedBox(
                    height: _hourHeight * 24,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const leftGutter = 58.0;
                        const rightPad = 12.0;
                        final trackWidth =
                            math.max(120.0, constraints.maxWidth - leftGutter - rightPad);

                        final nowMinutes =
                            widget.now.hour * 60 + widget.now.minute;
                        final nowTop = (nowMinutes / 60.0) * _hourHeight;

                        return Stack(
                          children: [
                            // Hour gridlines
                            for (var h = 0; h < 24; h++)
                              Positioned(
                                top: h * _hourHeight,
                                left: 0,
                                right: 0,
                                height: _hourHeight,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: leftGutter,
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          top: 4,
                                          right: 8,
                                        ),
                                        child: Text(
                                          '${h.toString().padLeft(2, '0')}:00',
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: rx.textMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          border: Border(
                                            top: BorderSide(
                                              color: rx.border,
                                              width: 0.7,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                            // Positioned timed events
                            for (final item in positioned)
                              _TimelineEventBlock(
                                item: item,
                                leftOffset: leftGutter +
                                    (item.colIndex * (trackWidth / item.colCount)),
                                width: (trackWidth / item.colCount) - 4,
                                hourHeight: _hourHeight,
                                now: widget.now,
                              ),

                            // Live "Now" indicator line
                            if (isToday)
                              Positioned(
                                top: math.max(0, nowTop - 5),
                                left: leftGutter - 5,
                                right: 8,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(
                                        color: rx.danger,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 1.8,
                                        color: rx.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<_PositionedEvent> _layoutTimedEvents(
    List<CalendarEventItem> events,
    DateTime day,
  ) {
    final dayStart = DateTime(day.year, day.month, day.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final items = <_PositionedEvent>[];

    for (final ev in events) {
      final rawStart = ev.start ?? dayStart;
      final rawEnd = ev.end ?? rawStart.add(const Duration(minutes: 45));
      final clampedStart = rawStart.isBefore(dayStart) ? dayStart : rawStart;
      final clampedEnd = rawEnd.isAfter(dayEnd) ? dayEnd : rawEnd;
      final startMin =
          clampedStart.difference(dayStart).inMinutes.clamp(0, 1410);
      final endMin = math.max(
        startMin + 30,
        clampedEnd.difference(dayStart).inMinutes.clamp(30, 1440),
      );
      items.add(_PositionedEvent(
        event: ev,
        startMinutes: startMin.toDouble(),
        endMinutes: endMin.toDouble(),
      ));
    }

    items.sort((a, b) => a.startMinutes.compareTo(b.startMinutes));

    // Simple sweep-line column assignment per overlapping cluster.
    var i = 0;
    while (i < items.length) {
      var clusterEnd = items[i].endMinutes;
      var j = i + 1;
      while (j < items.length && items[j].startMinutes < clusterEnd) {
        clusterEnd = math.max(clusterEnd, items[j].endMinutes);
        j++;
      }

      final cluster = items.sublist(i, j);
      final colEnds = <double>[];
      for (final node in cluster) {
        var assigned = -1;
        for (var c = 0; c < colEnds.length; c++) {
          if (colEnds[c] <= node.startMinutes) {
            assigned = c;
            colEnds[c] = node.endMinutes;
            break;
          }
        }
        if (assigned == -1) {
          assigned = colEnds.length;
          colEnds.add(node.endMinutes);
        }
        node.colIndex = assigned;
      }
      final count = math.max(1, colEnds.length);
      for (final node in cluster) {
        node.colCount = count;
      }
      i = j;
    }

    return items;
  }
}

class _PositionedEvent {
  final CalendarEventItem event;
  final double startMinutes;
  final double endMinutes;
  int colIndex = 0;
  int colCount = 1;

  _PositionedEvent({
    required this.event,
    required this.startMinutes,
    required this.endMinutes,
  });
}

class _TimelineEventBlock extends StatelessWidget {
  final _PositionedEvent item;
  final double leftOffset;
  final double width;
  final double hourHeight;
  final DateTime now;

  const _TimelineEventBlock({
    required this.item,
    required this.leftOffset,
    required this.width,
    required this.hourHeight,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final ev = item.event;
    final accent = eventAccentColor(context, ev);
    final top = (item.startMinutes / 60.0) * hourHeight + 1;
    final height = math.max(
      28.0,
      ((item.endMinutes - item.startMinutes) / 60.0) * hourHeight - 2,
    );
    final ended = ev.lifecycleAt(now) == EventLifecycle.ended;

    return Positioned(
      top: top,
      left: leftOffset,
      width: math.max(48.0, width),
      height: height,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => showCalendarEventDetailSheet(context, ev),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: ended ? 0.09 : 0.16),
            borderRadius: BorderRadius.circular(14),
            border: Border(
              left: BorderSide(color: accent, width: 3.5),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                ev.title,
                maxLines: height > 50 ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: ended ? rx.textSecondary : rx.textPrimary,
                ),
              ),
              if (height >= 40) ...[
                const SizedBox(height: 2),
                Text(
                  formatEventRange(ev),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Shared Agenda Row & Search Results
// =============================================================================

class _CalendarAgendaRow extends StatelessWidget {
  final CalendarEventItem event;
  final DateTime now;
  final bool compactPadding;

  const _CalendarAgendaRow({
    required this.event,
    required this.now,
    this.compactPadding = false,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final badge = eventBadgeStyle(context, event, now);
    final accent = eventAccentColor(context, event);
    final ended = event.lifecycleAt(now) == EventLifecycle.ended;
    final ongoing = event.lifecycleAt(now) == EventLifecycle.ongoing;
    final startLabel = event.isAllDay || event.start == null
        ? 'All day'
        : DateFormat('HH:mm').format(event.start!);
    final endLabel = event.isAllDay || event.end == null
        ? null
        : DateFormat('HH:mm').format(event.end!);

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => showCalendarEventDetailSheet(context, event),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compactPadding ? 4 : 16,
          vertical: compactPadding ? 9 : 12,
        ),
        child: Row(
          children: [
            Container(
              width: 3.5,
              height: 34,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 54,
              padding: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: ongoing ? badge.color.withValues(alpha: 0.14) : rx.card,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  Text(
                    startLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: ongoing
                          ? badge.color
                          : (ended ? rx.textMuted : rx.textPrimary),
                    ),
                  ),
                  if (endLabel != null)
                    Text(
                      endLabel,
                      style: TextStyle(
                        fontSize: 10,
                        color: rx.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: ended ? rx.textMuted : rx.textPrimary,
                    ),
                  ),
                  if (event.location != null &&
                      event.location!.trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.place_outlined,
                            size: 12.5, color: rx.textMuted),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            event.location!.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: rx.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            OneUiPillBadge(label: badge.label, color: badge.color),
          ],
        ),
      ),
    );
  }
}

class _SearchResultsList extends StatelessWidget {
  final String query;
  final List<CalendarEventItem> results;
  final DateTime now;
  final ValueChanged<DateTime> onJumpToDate;

  const _SearchResultsList({
    required this.query,
    required this.results,
    required this.now,
    required this.onJumpToDate,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: OneUiCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search_off_rounded, size: 32, color: rx.textMuted),
                const SizedBox(height: 10),
                Text(
                  'No events match "$query"',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
      itemCount: results.length,
      itemBuilder: (context, idx) {
        final ev = results[idx];
        final dateStr = ev.start != null
            ? DateFormat('EEE, MMM d, yyyy').format(ev.start!)
            : 'Scheduled';
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OneUiCard(
            onTap: () => showCalendarEventDetailSheet(context, ev),
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ev.title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: rx.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$dateStr • ${formatEventRange(ev)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: rx.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (ev.start != null)
                  TextButton(
                    onPressed: () => onJumpToDate(ev.start!),
                    child: const Text('Go to date'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MonthEventChip extends StatelessWidget {
  final CalendarEventItem event;
  final bool inMonth;

  const _MonthEventChip({
    required this.event,
    required this.inMonth,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final color = eventAccentColor(context, event);
    return Container(
      width: double.infinity,
      height: 15,
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: color.withValues(alpha: inMonth ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        event.title,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w600,
          height: 1.0,
          color: inMonth ? color : rx.textMuted,
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      color: rx.danger.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: rx.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: rx.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
