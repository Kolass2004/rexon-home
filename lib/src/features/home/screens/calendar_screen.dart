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
    this.initialView = CalendarViewMode.month,
    this.onOpenSettings,
  });

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showSearch = false;
  bool _showDayTimeline = false;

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

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _relativeOffsetLabel(DateTime selected, DateTime today) {
    final diff = DateTime(selected.year, selected.month, selected.day)
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'In 1 day';
    if (diff == -1) return 'Yesterday';
    if (diff > 1) return 'In $diff days';
    return '${diff.abs()} days ago';
  }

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
                    final label =
                        DateFormat('MMM').format(DateTime(pickerYear, m));
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () =>
                          Navigator.of(ctx).pop(DateTime(pickerYear, m, 1)),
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
    final isTodaySelected = _sameDay(cal.selectedDate, today);

    final bool usesSurfaceHeader = cal.viewMode == CalendarViewMode.month ||
        cal.viewMode == CalendarViewMode.week ||
        cal.viewMode == CalendarViewMode.year;
    final headerBg = usesSurfaceHeader ? rx.surface : rx.bg;

    final String mainHeading;
    final String? subHeading;
    switch (cal.viewMode) {
      case CalendarViewMode.year:
        mainHeading = '${cal.focusedMonth.year}';
        subHeading = null;
      case CalendarViewMode.month:
        mainHeading = DateFormat('yyyy / MM').format(cal.focusedMonth);
        subHeading = _relativeOffsetLabel(cal.selectedDate, today);
      case CalendarViewMode.week:
        mainHeading = DateFormat('yyyy / MM').format(cal.selectedDate);
        final wStart = cal.selectedDate
            .subtract(Duration(days: cal.selectedDate.weekday % 7));
        final wEnd = wStart.add(const Duration(days: 6));
        subHeading = wStart.month == wEnd.month
            ? '${DateFormat('MMM d').format(wStart)}–${wEnd.day}'
            : '${DateFormat('MMM d').format(wStart)}–${DateFormat('MMM d').format(wEnd)}';
      case CalendarViewMode.day:
        mainHeading = '';
        subHeading = null;
    }

    return Scaffold(
      backgroundColor:
          cal.viewMode == CalendarViewMode.year ? rx.surface : rx.bg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                // Minimal One UI Top Bar
                Container(
                  color: headerBg,
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: rx.textPrimary,
                        ),
                      ),
                      if (mainHeading.isNotEmpty)
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _pickMonthYear(context, cal),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 4,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Text(
                                    mainHeading,
                                    style: TextStyle(
                                      fontFamily: AppTheme.headerFont,
                                      fontSize: 25,
                                      fontWeight: FontWeight.w700,
                                      color: rx.textPrimary,
                                      letterSpacing: -0.6,
                                    ),
                                  ),
                                  if (subHeading != null) ...[
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        subHeading,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                          color: rx.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      if (cal.loading)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: rx.accent,
                            ),
                          ),
                        ),
                      if (auth.isSignedIn && auth.hasScopes)
                        IconButton(
                          onPressed: () =>
                              openCreateEventInGoogleCalendar(cal.selectedDate),
                          icon: Icon(
                            Icons.add_rounded,
                            size: 26,
                            color: rx.textPrimary,
                          ),
                          tooltip: 'Add event',
                        ),
                      PopupMenuButton<String>(
                        icon: Icon(
                          Icons.more_vert_rounded,
                          color: rx.textPrimary,
                        ),
                        color: rx.surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        onSelected: (value) async {
                          switch (value) {
                            case 'search':
                              setState(() {
                                _showSearch = !_showSearch;
                                if (!_showSearch) {
                                  _searchCtrl.clear();
                                  ref
                                      .read(calendarProvider.notifier)
                                      .setSearchQuery('');
                                }
                              });
                            case 'today':
                              await ref
                                  .read(calendarProvider.notifier)
                                  .goToToday();
                            case 'refresh':
                              await ref
                                  .read(calendarProvider.notifier)
                                  .refresh();
                            case 'jump':
                              await _pickMonthYear(context, cal);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'search',
                            child: Row(
                              children: [
                                Icon(Icons.search_rounded, size: 18),
                                SizedBox(width: 10),
                                Text('Search events'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'today',
                            child: Row(
                              children: [
                                Icon(Icons.today_rounded, size: 18),
                                SizedBox(width: 10),
                                Text('Jump to Today'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'jump',
                            child: Row(
                              children: [
                                Icon(Icons.calendar_month_outlined, size: 18),
                                SizedBox(width: 10),
                                Text('Go to date'),
                              ],
                            ),
                          ),
                          PopupMenuItem(
                            value: 'refresh',
                            child: Row(
                              children: [
                                Icon(Icons.refresh_rounded, size: 18),
                                SizedBox(width: 10),
                                Text('Sync calendar'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (_showSearch)
                  Container(
                    color: headerBg,
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                    child: TextField(
                      controller: _searchCtrl,
                      autofocus: true,
                      onChanged: (val) => ref
                          .read(calendarProvider.notifier)
                          .setSearchQuery(val),
                      decoration: InputDecoration(
                        hintText: 'Search events, locations, organizers...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            ref
                                .read(calendarProvider.notifier)
                                .setSearchQuery('');
                            setState(() => _showSearch = false);
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),

                Expanded(
                  child: _buildBody(context, cal, auth, now, today),
                ),
              ],
            ),

            // Floating Today pill (shown cleanly above the bottom nav bar)
            if (!isTodaySelected &&
                auth.isSignedIn &&
                auth.hasScopes &&
                cal.searchQuery.trim().isEmpty)
              Positioned(
                right: 20,
                bottom: 92 + MediaQuery.of(context).padding.bottom,
                child: Material(
                  color: rx.accent,
                  elevation: 4,
                  shadowColor: rx.accent.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => ref.read(calendarProvider.notifier).goToToday(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        '${today.day}',
                        style: TextStyle(
                          fontFamily: AppTheme.headerFont,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: rx.onAccent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Floating One UI Bottom Switcher Bar (Year | Month | Week | Day)
            Positioned(
              left: 18,
              right: 18,
              bottom: 14 + MediaQuery.of(context).padding.bottom,
              child: _FloatingCalendarNavBar(
                mode: cal.viewMode,
                todayDay: today.day,
                onChanged: (m) {
                  if (m != CalendarViewMode.day && _showDayTimeline) {
                    setState(() => _showDayTimeline = false);
                  }
                  ref.read(calendarProvider.notifier).setViewMode(m);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    CalendarState cal,
    GoogleAuthState auth,
    DateTime now,
    DateTime today,
  ) {
    final rx = context.rx;

    if (!auth.isRestoring && (!auth.isSignedIn || !auth.hasScopes)) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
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
                      ? 'Sign in with Google inside Settings to view year, month, week, and day schedules.'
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
                        await ref.read(googleAuthProvider.notifier).signIn();
                        await ref.read(calendarProvider.notifier).refresh();
                      }
                    } else {
                      await ref
                          .read(googleAuthProvider.notifier)
                          .authorizeCalendarAndMail();
                      await ref.read(calendarProvider.notifier).refresh();
                    }
                  },
                  icon: Icon(
                    !auth.isSignedIn
                        ? Icons.login_rounded
                        : Icons.verified_user_outlined,
                    size: 18,
                  ),
                  label: Text(
                    !auth.isSignedIn
                        ? 'Sign in with Google'
                        : 'Authorize Calendar',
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
          ref.read(calendarProvider.notifier).setViewMode(CalendarViewMode.month);
        },
      );
    }

    return switch (cal.viewMode) {
      CalendarViewMode.year => _YearGridView(
          year: cal.focusedMonth.year,
          today: today,
          onSelectMonth: (month) async {
            await ref
                .read(calendarProvider.notifier)
                .selectDate(DateTime(cal.focusedMonth.year, month, 1));
            ref
                .read(calendarProvider.notifier)
                .setViewMode(CalendarViewMode.month);
          },
          onStepYear: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
        ),
      CalendarViewMode.month => _MonthSheetView(
          cal: cal,
          now: now,
          today: today,
          onSelectDate: (d) =>
              ref.read(calendarProvider.notifier).selectDate(d),
          onStepMonth: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
          onRefresh: () => ref.read(calendarProvider.notifier).refresh(),
        ),
      CalendarViewMode.week => _WeekSheetView(
          cal: cal,
          now: now,
          today: today,
          onSelectDate: (d) =>
              ref.read(calendarProvider.notifier).selectDate(d),
          onStepWeek: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
          onRefresh: () => ref.read(calendarProvider.notifier).refresh(),
          onOpenDay: (d) async {
            await ref.read(calendarProvider.notifier).selectDate(d);
            ref
                .read(calendarProvider.notifier)
                .setViewMode(CalendarViewMode.day);
          },
        ),
      CalendarViewMode.day => _DayHeroView(
          cal: cal,
          now: now,
          today: today,
          showTimeline: _showDayTimeline,
          onToggleTimeline: () =>
              setState(() => _showDayTimeline = !_showDayTimeline),
          onStepDay: (delta) =>
              ref.read(calendarProvider.notifier).stepPeriod(delta),
          onRefresh: () => ref.read(calendarProvider.notifier).refresh(),
        ),
    };
  }
}

// =============================================================================
// Floating Bottom Pill Navigation Bar (Year | Month | Week | Day)
// =============================================================================

class _FloatingCalendarNavBar extends StatelessWidget {
  final CalendarViewMode mode;
  final int todayDay;
  final ValueChanged<CalendarViewMode> onChanged;

  const _FloatingCalendarNavBar({
    required this.mode,
    required this.todayDay,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isDark = context.isDark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: rx.surface.withValues(alpha: isDark ? 0.94 : 0.96),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: rx.border,
          width: isDark ? 0.8 : 0.7,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.45)
                : const Color(0x180F172A),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          _NavTabItem(
            label: 'Year',
            selected: mode == CalendarViewMode.year,
            icon: Icons.calendar_view_month_outlined,
            onTap: () => onChanged(CalendarViewMode.year),
          ),
          _NavTabItem(
            label: 'Month',
            selected: mode == CalendarViewMode.month,
            icon: Icons.date_range_outlined,
            onTap: () => onChanged(CalendarViewMode.month),
          ),
          _NavTabItem(
            label: 'Week',
            selected: mode == CalendarViewMode.week,
            icon: Icons.view_week_outlined,
            onTap: () => onChanged(CalendarViewMode.week),
          ),
          _NavTabItem(
            label: 'Day',
            selected: mode == CalendarViewMode.day,
            dayBadge: '$todayDay',
            onTap: () => onChanged(CalendarViewMode.day),
          ),
        ],
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  final String label;
  final bool selected;
  final IconData? icon;
  final String? dayBadge;
  final VoidCallback onTap;

  const _NavTabItem({
    required this.label,
    required this.selected,
    this.icon,
    this.dayBadge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final fg = selected ? rx.textPrimary : rx.textSecondary;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: selected ? rx.card : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dayBadge != null)
                Container(
                  width: 21,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5.5),
                    border: Border.all(
                      color: fg,
                      width: 1.7,
                    ),
                  ),
                  child: Text(
                    dayBadge!,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: fg,
                      height: 1.0,
                    ),
                  ),
                )
              else
                Icon(icon, size: 20, color: fg),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// 1. Year View (3x4 Mini-Month Grid matching Screenshot 2)
// =============================================================================

class _YearGridView extends StatelessWidget {
  final int year;
  final DateTime today;
  final ValueChanged<int> onSelectMonth;
  final ValueChanged<int> onStepYear;

  const _YearGridView({
    required this.year,
    required this.today,
    required this.onSelectMonth,
    required this.onStepYear,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v > 250) onStepYear(-1);
        if (v < -250) onStepYear(1);
      },
      child: GridView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          104 + MediaQuery.of(context).padding.bottom,
        ),
        itemCount: 12,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 0.73,
        ),
        itemBuilder: (context, idx) {
          final month = idx + 1;
          final isCurrentMonth = year == today.year && month == today.month;
          final monthName = DateFormat('MMM').format(DateTime(year, month));
          final first = DateTime(year, month, 1);
          final leading = first.weekday % 7;
          final daysInMonth = DateTime(year, month + 1, 0).day;

          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onSelectMonth(month),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    monthName,
                    style: TextStyle(
                      fontFamily: AppTheme.headerFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: isCurrentMonth ? rx.accent : rx.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: const ['S', 'M', 'T', 'W', 'T', 'F', 'S']
                        .map(
                          (d) => Expanded(
                            child: Center(
                              child: Text(
                                d,
                                style: TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  color: rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      itemCount: leading + daysInMonth,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        childAspectRatio: 1.0,
                      ),
                      itemBuilder: (_, cellIdx) {
                        if (cellIdx < leading) return const SizedBox.shrink();
                        final dayNum = cellIdx - leading + 1;
                        final date = DateTime(year, month, dayNum);
                        final isToday = year == today.year &&
                            month == today.month &&
                            dayNum == today.day;
                        final isWeekend = date.weekday == DateTime.sunday ||
                            date.weekday == DateTime.saturday;
                        return Center(
                          child: Container(
                            width: 15,
                            height: 15,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isToday ? rx.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              '$dayNum',
                              style: TextStyle(
                                fontSize: 8.8,
                                fontWeight:
                                    isToday ? FontWeight.w800 : FontWeight.w500,
                                color: isToday
                                    ? rx.onAccent
                                    : (isWeekend
                                        ? rx.accent
                                        : rx.textPrimary),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// =============================================================================
// 2. Month View (Clean Top Surface Sheet + Floating Event Cards — Screenshot 1)
// =============================================================================

class _MonthSheetView extends StatelessWidget {
  final CalendarState cal;
  final DateTime now;
  final DateTime today;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepMonth;
  final Future<void> Function() onRefresh;

  const _MonthSheetView({
    required this.cal,
    required this.now,
    required this.today,
    required this.onSelectDate,
    required this.onStepMonth,
    required this.onRefresh,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final monthFirst = DateTime(cal.focusedMonth.year, cal.focusedMonth.month, 1);
    final leadingEmpty = monthFirst.weekday % 7;
    final gridStart = monthFirst.subtract(Duration(days: leadingEmpty));
    final daysInMonth =
        DateTime(cal.focusedMonth.year, cal.focusedMonth.month + 1, 0).day;
    final totalCells = ((leadingEmpty + daysInMonth) > 35) ? 42 : 35;

    final selectedEvents = cal.eventsForDate(cal.selectedDate);

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: rx.accent,
      child: ListView(
        padding: EdgeInsets.only(
          bottom: 110 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          // Top One UI Month Sheet
          GestureDetector(
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v > 250) onStepMonth(-1);
              if (v < -250) onStepMonth(1);
            },
            child: Container(
              decoration: BoxDecoration(
                color: rx.surface,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
                boxShadow: context.isDark
                    ? null
                    : [
                        BoxShadow(
                          color: rx.shadow,
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Column(
                children: [
                  Row(
                    children: const [
                      'SUN',
                      'MON',
                      'TUE',
                      'WED',
                      'THU',
                      'FRI',
                      'SAT',
                    ]
                        .map(
                          (d) => Expanded(
                            child: Center(
                              child: Text(
                                d,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                  color: rx.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: totalCells,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 6,
                      crossAxisSpacing: 4,
                      mainAxisExtent: 46,
                    ),
                    itemBuilder: (_, idx) {
                      final day = gridStart.add(Duration(days: idx));
                      final inMonth = day.month == cal.focusedMonth.month;
                      final isToday = _sameDay(day, today);
                      final isSelected = _sameDay(day, cal.selectedDate);
                      final isWeekend = day.weekday == DateTime.sunday ||
                          day.weekday == DateTime.saturday;
                      final dayEvents = cal.eventsForDate(day);

                      return _OneUiDateSquircleCell(
                        dayNumber: day.day,
                        inMonth: inMonth,
                        isToday: isToday,
                        isSelected: isSelected,
                        isWeekend: isWeekend,
                        dotColor: dayEvents.isEmpty
                            ? null
                            : (isToday
                                ? rx.onAccent.withValues(alpha: 0.85)
                                : (inMonth
                                    ? rx.textMuted.withValues(alpha: 0.65)
                                    : rx.textMuted.withValues(alpha: 0.25))),
                        onTap: () => onSelectDate(day),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 34,
                    height: 3.5,
                    decoration: BoxDecoration(
                      color: rx.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 14),

          if (cal.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: _ErrorBanner(message: cal.error!),
            ),

          if (selectedEvents.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: OneUiCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 20,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.event_available_rounded,
                      size: 20,
                      color: rx.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'No events on ${DateFormat('EEE, MMM d').format(cal.selectedDate)}',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: rx.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          openCreateEventInGoogleCalendar(cal.selectedDate),
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  for (var i = 0; i < selectedEvents.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _OneUiFloatingEventCard(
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

class _OneUiDateSquircleCell extends StatelessWidget {
  final int dayNumber;
  final bool inMonth;
  final bool isToday;
  final bool isSelected;
  final bool isWeekend;
  final Color? dotColor;
  final VoidCallback onTap;

  const _OneUiDateSquircleCell({
    required this.dayNumber,
    required this.inMonth,
    required this.isToday,
    required this.isSelected,
    required this.isWeekend,
    required this.dotColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;

    final Color textColor;
    if (isToday) {
      textColor = rx.onAccent;
    } else if (!inMonth) {
      textColor = rx.textMuted.withValues(alpha: 0.42);
    } else if (isWeekend) {
      textColor = rx.accent;
    } else {
      textColor = rx.textPrimary;
    }

    return Center(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: isToday ? rx.accent : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: !isToday && isSelected
                ? Border.all(color: rx.accent, width: 1.5)
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '$dayNumber',
                style: TextStyle(
                  fontFamily: AppTheme.headerFont,
                  fontSize: 15.5,
                  fontWeight:
                      isToday || isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: textColor,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: dotColor ?? Colors.transparent,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OneUiFloatingEventCard extends StatelessWidget {
  final CalendarEventItem event;
  final DateTime now;

  const _OneUiFloatingEventCard({
    required this.event,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final ended = event.lifecycleAt(now) == EventLifecycle.ended;
    final badge = eventBadgeStyle(context, event, now);
    final accent = eventAccentColor(context, event);

    return OneUiCard(
      radius: 22,
      onTap: () => showCalendarEventDetailSheet(context, event),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: ended ? accent.withValues(alpha: 0.45) : accent,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  style: TextStyle(
                    fontFamily: AppTheme.headerFont,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    color: ended
                        ? rx.textPrimary.withValues(alpha: 0.48)
                        : rx.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  formatEventRange(event),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: ended
                        ? rx.textSecondary.withValues(alpha: 0.55)
                        : rx.textSecondary,
                  ),
                ),
                if (event.location != null &&
                    event.location!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    event.location!.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: ended
                          ? rx.textMuted.withValues(alpha: 0.55)
                          : rx.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          OneUiPillBadge(label: badge.label, color: badge.color),
        ],
      ),
    );
  }
}

// =============================================================================
// 3. Week View (Matching Top Sheet Strip + Clean Floating Cards)
// =============================================================================

class _WeekSheetView extends StatelessWidget {
  final CalendarState cal;
  final DateTime now;
  final DateTime today;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<int> onStepWeek;
  final Future<void> Function() onRefresh;
  final ValueChanged<DateTime> onOpenDay;

  const _WeekSheetView({
    required this.cal,
    required this.now,
    required this.today,
    required this.onSelectDate,
    required this.onStepWeek,
    required this.onRefresh,
    required this.onOpenDay,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final weekStart =
        cal.selectedDate.subtract(Duration(days: cal.selectedDate.weekday % 7));
    final weekDays = List.generate(7, (i) => weekStart.add(Duration(days: i)));

    return Column(
      children: [
        GestureDetector(
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v > 250) onStepWeek(-1);
            if (v < -250) onStepWeek(1);
          },
          child: Container(
            decoration: BoxDecoration(
              color: rx.surface,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(28),
              ),
              boxShadow: context.isDark
                  ? null
                  : [
                      BoxShadow(
                        color: rx.shadow,
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
            ),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
            child: Column(
              children: [
                Row(
                  children: const [
                    'SUN',
                    'MON',
                    'TUE',
                    'WED',
                    'THU',
                    'FRI',
                    'SAT',
                  ]
                      .map(
                        (d) => Expanded(
                          child: Center(
                            child: Text(
                              d,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.4,
                                color: rx.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 10),
                Row(
                  children: weekDays.map((day) {
                    final isToday = _sameDay(day, today);
                    final isSelected = _sameDay(day, cal.selectedDate);
                    final isWeekend = day.weekday == DateTime.sunday ||
                        day.weekday == DateTime.saturday;
                    final hasEvents = cal.eventsForDate(day).isNotEmpty;

                    return Expanded(
                      child: _OneUiDateSquircleCell(
                        dayNumber: day.day,
                        inMonth: true,
                        isToday: isToday,
                        isSelected: isSelected,
                        isWeekend: isWeekend,
                        dotColor: hasEvents
                            ? (isToday
                                ? rx.onAccent.withValues(alpha: 0.85)
                                : rx.textMuted.withValues(alpha: 0.65))
                            : null,
                        onTap: () => onSelectDate(day),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: onRefresh,
            color: rx.accent,
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(
                16,
                14,
                16,
                110 + MediaQuery.of(context).padding.bottom,
              ),
              itemCount: weekDays.length,
              itemBuilder: (context, idx) {
                final day = weekDays[idx];
                final dayEvents = cal.eventsForDate(day);
                final isToday = _sameDay(day, today);
                final isSelected = _sameDay(day, cal.selectedDate);

                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => onOpenDay(day),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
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
                                  color: isToday || isSelected
                                      ? rx.accent
                                      : rx.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                dayEvents.isEmpty
                                    ? 'Free'
                                    : '${dayEvents.length} event${dayEvents.length == 1 ? '' : 's'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rx.textMuted,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: rx.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (dayEvents.isEmpty)
                        OneUiCard(
                          onTap: () => openCreateEventInGoogleCalendar(day),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Text(
                            'No scheduled events',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: rx.textMuted,
                            ),
                          ),
                        )
                      else
                        for (var eIdx = 0; eIdx < dayEvents.length; eIdx++) ...[
                          if (eIdx > 0) const SizedBox(height: 8),
                          _OneUiFloatingEventCard(
                            event: dayEvents[eIdx],
                            now: now,
                          ),
                        ],
                    ],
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
// 4. Day View (Scenic Hero Card + Floating Event Cards + 24h Timeline Toggle)
// =============================================================================

class _DayHeroView extends StatelessWidget {
  final CalendarState cal;
  final DateTime now;
  final DateTime today;
  final bool showTimeline;
  final VoidCallback onToggleTimeline;
  final ValueChanged<int> onStepDay;
  final Future<void> Function() onRefresh;

  const _DayHeroView({
    required this.cal,
    required this.now,
    required this.today,
    required this.showTimeline,
    required this.onToggleTimeline,
    required this.onStepDay,
    required this.onRefresh,
  });

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final selected = cal.selectedDate;
    final dayEvents = cal.eventsForDate(selected);
    final heroHeight = math.max(
      280.0,
      math.min(430.0, MediaQuery.of(context).size.height * 0.50),
    );

    if (showTimeline) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: OneUiCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => onStepDay(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          _sameDay(selected, today)
                              ? 'Today • ${DateFormat('EEE, MMM d').format(selected)}'
                              : DateFormat('EEEE, MMM d').format(selected),
                          style: TextStyle(
                            fontFamily: AppTheme.headerFont,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: rx.textPrimary,
                          ),
                        ),
                        Text(
                          '${dayEvents.length} scheduled item${dayEvents.length == 1 ? '' : 's'}',
                          style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => onStepDay(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                    visualDensity: VisualDensity.compact,
                  ),
                  TextButton(
                    onPressed: onToggleTimeline,
                    child: const Text('Card'),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _DayTimelineBody(
              selected: selected,
              dayEvents: dayEvents,
              now: now,
              today: today,
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: rx.accent,
      child: GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v > 250) onStepDay(-1);
          if (v < -250) onStepDay(1);
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            6,
            16,
            110 + MediaQuery.of(context).padding.bottom,
          ),
          children: [
            // Scenic Day Hero Card matching Screenshot 3
            ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: SizedBox(
                height: heroHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      'assets/images/calendar_day_hero.jpg',
                      fit: BoxFit.cover,
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.36),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.18),
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                DateFormat('yyyy / MM').format(selected),
                                style: const TextStyle(
                                  fontFamily: AppTheme.headerFont,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                DateFormat('EEEE').format(selected),
                                style: const TextStyle(
                                  fontFamily: AppTheme.headerFont,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${selected.day}',
                            style: const TextStyle(
                              fontFamily: AppTheme.headerFont,
                              fontSize: 54,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              height: 1.0,
                              letterSpacing: -1.5,
                            ),
                          ),
                          const Spacer(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Material(
                                color: Colors.black.withValues(alpha: 0.36),
                                borderRadius: BorderRadius.circular(999),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: onToggleTimeline,
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.schedule_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'Timeline',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),

            if (dayEvents.isEmpty)
              OneUiCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 20,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.event_available_rounded,
                      size: 20,
                      color: rx.textMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Free day — nothing scheduled',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: rx.textSecondary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => openCreateEventInGoogleCalendar(selected),
                      child: const Text('Add'),
                    ),
                  ],
                ),
              )
            else ...[
              for (var i = 0; i < dayEvents.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _OneUiFloatingEventCard(
                  event: dayEvents[i],
                  now: now,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 24-Hour Day Timeline (opened from Day View "Timeline" pill)
// =============================================================================

class _DayTimelineBody extends StatefulWidget {
  final DateTime selected;
  final List<CalendarEventItem> dayEvents;
  final DateTime now;
  final DateTime today;

  const _DayTimelineBody({
    required this.selected,
    required this.dayEvents,
    required this.now,
    required this.today,
  });

  @override
  State<_DayTimelineBody> createState() => _DayTimelineBodyState();
}

class _DayTimelineBodyState extends State<_DayTimelineBody> {
  static const double _hourHeight = 64.0;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToActiveHour());
  }

  @override
  void didUpdateWidget(covariant _DayTimelineBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToActiveHour());
    }
  }

  void _jumpToActiveHour() {
    if (!_scroll.hasClients) return;
    final timed = widget.dayEvents.where((e) => !e.isAllDay && e.start != null);
    final isToday = _sameDay(widget.selected, widget.today);
    double targetHour;
    if (isToday) {
      targetHour = math.max(0, widget.now.hour - 1.5);
    } else if (timed.isNotEmpty) {
      targetHour = math.max(0, timed.first.start!.hour - 1.0);
    } else {
      targetHour = 7.0;
    }
    final offset = (targetHour * _hourHeight).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.animateTo(
      offset,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final allDayEvents = widget.dayEvents.where((e) => e.isAllDay).toList();
    final timedEvents = widget.dayEvents.where((e) => !e.isAllDay).toList();
    final positioned = _layoutTimedEvents(timedEvents, widget.selected);
    final isToday = _sameDay(widget.selected, widget.today);

    return Column(
      children: [
        if (allDayEvents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: OneUiCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Wrap(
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
                        'All day • ${ev.title}',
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
            ),
          ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: OneUiCard(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.only(
                    bottom: 110 + MediaQuery.of(context).padding.bottom,
                  ),
                  child: SizedBox(
                    height: _hourHeight * 24,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const leftGutter = 58.0;
                        const rightPad = 12.0;
                        final trackWidth = math.max(
                          120.0,
                          constraints.maxWidth - leftGutter - rightPad,
                        );
                        final nowMinutes =
                            widget.now.hour * 60 + widget.now.minute;
                        final nowTop = (nowMinutes / 60.0) * _hourHeight;

                        return Stack(
                          children: [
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
                            for (final item in positioned)
                              _TimelineEventBlock(
                                item: item,
                                leftOffset: leftGutter +
                                    (item.colIndex *
                                        (trackWidth / item.colCount)),
                                width: (trackWidth / item.colCount) - 4,
                                hourHeight: _hourHeight,
                                now: widget.now,
                              ),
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
// Search Results & Error Banner
// =============================================================================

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
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 110),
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
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        110 + MediaQuery.of(context).padding.bottom,
      ),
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
