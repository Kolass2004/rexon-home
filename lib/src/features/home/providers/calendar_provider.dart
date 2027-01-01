import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';

enum CalendarViewMode { year, month, week, day }

class CalendarState {
  final CalendarViewMode viewMode;
  final int focusedYear;
  final DateTime focusedMonth;
  final DateTime monthSelectedDate;
  final DateTime weekSelectedDate;
  final DateTime daySelectedDate;
  final List<CalendarEventItem> events;
  final bool loading;
  final String? error;
  final String searchQuery;
  final DateTime? loadedStart;
  final DateTime? loadedEnd;

  const CalendarState({
    this.viewMode = CalendarViewMode.month,
    required this.focusedYear,
    required this.focusedMonth,
    required this.monthSelectedDate,
    required this.weekSelectedDate,
    required this.daySelectedDate,
    this.events = const [],
    this.loading = false,
    this.error,
    this.searchQuery = '',
    this.loadedStart,
    this.loadedEnd,
  });

  DateTime get activeDate => switch (viewMode) {
        CalendarViewMode.year => DateTime(focusedYear, DateTime.now().month, 1),
        CalendarViewMode.month => monthSelectedDate,
        CalendarViewMode.week => weekSelectedDate,
        CalendarViewMode.day => daySelectedDate,
      };

  List<CalendarEventItem> eventsForDate(DateTime day) {
    final q = searchQuery.trim().toLowerCase();
    return events.where((ev) {
      if (!ev.occursOnDate(day)) return false;
      if (q.isEmpty) return true;
      return _matchesQuery(ev, q);
    }).toList();
  }

  List<CalendarEventItem> searchResults() {
    final q = searchQuery.trim().toLowerCase();
    if (q.isEmpty) return events;
    return events.where((ev) => _matchesQuery(ev, q)).toList();
  }

  static bool _matchesQuery(CalendarEventItem ev, String q) {
    return ev.title.toLowerCase().contains(q) ||
        (ev.location?.toLowerCase().contains(q) ?? false) ||
        (ev.organizer?.toLowerCase().contains(q) ?? false) ||
        (ev.description?.toLowerCase().contains(q) ?? false) ||
        (ev.calendarName?.toLowerCase().contains(q) ?? false);
  }

  CalendarState copyWith({
    CalendarViewMode? viewMode,
    int? focusedYear,
    DateTime? focusedMonth,
    DateTime? monthSelectedDate,
    DateTime? weekSelectedDate,
    DateTime? daySelectedDate,
    List<CalendarEventItem>? events,
    bool? loading,
    String? error,
    bool clearError = false,
    String? searchQuery,
    DateTime? loadedStart,
    DateTime? loadedEnd,
  }) {
    return CalendarState(
      viewMode: viewMode ?? this.viewMode,
      focusedYear: focusedYear ?? this.focusedYear,
      focusedMonth: focusedMonth ?? this.focusedMonth,
      monthSelectedDate: monthSelectedDate ?? this.monthSelectedDate,
      weekSelectedDate: weekSelectedDate ?? this.weekSelectedDate,
      daySelectedDate: daySelectedDate ?? this.daySelectedDate,
      events: events ?? this.events,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      searchQuery: searchQuery ?? this.searchQuery,
      loadedStart: loadedStart ?? this.loadedStart,
      loadedEnd: loadedEnd ?? this.loadedEnd,
    );
  }
}

class CalendarNotifier extends StateNotifier<CalendarState> {
  static const _storage = FlutterSecureStorage();
  static const _cacheKey = 'rexon_home_calendar_range_cache_v1';

  final Ref _ref;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  bool _initialized = false;
  final Map<int, Future<void>> _inFlightYears = {};

  CalendarNotifier(this._ref)
      : super(
          CalendarState(
            focusedYear: DateTime.now().year,
            focusedMonth: DateTime(DateTime.now().year, DateTime.now().month),
            monthSelectedDate: _dateOnly(DateTime.now()),
            weekSelectedDate: _dateOnly(DateTime.now()),
            daySelectedDate: _dateOnly(DateTime.now()),
          ),
        ) {
    _bootstrap();
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  Future<void> _bootstrap() async {
    if (_initialized) return;
    _initialized = true;

    // Seed immediately with today's already-loaded Home events and disk cache.
    final homeEvents = _ref.read(homeProvider).events;
    List<CalendarEventItem> initial = List<CalendarEventItem>.from(homeEvents);

    try {
      final raw = await _storage.read(key: _cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          final cached = list
              .whereType<Map<String, dynamic>>()
              .map(CalendarEventItem.fromJson)
              .toList();
          initial = _mergeEvents(cached, homeEvents);
        }
      }
    } catch (_) {}

    if (initial.isNotEmpty && mounted) {
      state = state.copyWith(events: initial);
    }

    await ensureRangeLoaded(state.focusedMonth, forceRefresh: false);
  }

  void setViewMode(CalendarViewMode mode) {
    state = state.copyWith(viewMode: mode);
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  void selectMonthDate(DateTime date) {
    final normalized = _dateOnly(date);
    state = state.copyWith(
      monthSelectedDate: normalized,
      focusedMonth: DateTime(normalized.year, normalized.month),
    );
    unawaited(ensureRangeLoaded(normalized));
  }

  void selectWeekDate(DateTime date) {
    final normalized = _dateOnly(date);
    state = state.copyWith(weekSelectedDate: normalized);
    unawaited(ensureRangeLoaded(normalized));
  }

  void selectDayDate(DateTime date) {
    final normalized = _dateOnly(date);
    state = state.copyWith(daySelectedDate: normalized);
    unawaited(ensureRangeLoaded(normalized));
  }

  void selectDateForActiveMode(DateTime date) {
    final normalized = _dateOnly(date);
    switch (state.viewMode) {
      case CalendarViewMode.year:
        state = state.copyWith(focusedYear: normalized.year);
        unawaited(ensureRangeLoaded(normalized));
      case CalendarViewMode.month:
        selectMonthDate(normalized);
      case CalendarViewMode.week:
        selectWeekDate(normalized);
      case CalendarViewMode.day:
        selectDayDate(normalized);
    }
  }

  void openMonthInstant(int year, int month) {
    final targetMonth = DateTime(year, month, 1);
    final today = _dateOnly(DateTime.now());
    final nextSelected = (today.year == year && today.month == month)
        ? today
        : ((state.monthSelectedDate.year == year &&
                state.monthSelectedDate.month == month)
            ? state.monthSelectedDate
            : targetMonth);
    state = state.copyWith(
      viewMode: CalendarViewMode.month,
      focusedMonth: targetMonth,
      monthSelectedDate: nextSelected,
    );
    unawaited(ensureRangeLoaded(targetMonth));
  }

  void openDayInstant(DateTime date) {
    final normalized = _dateOnly(date);
    state = state.copyWith(
      viewMode: CalendarViewMode.day,
      daySelectedDate: normalized,
    );
    unawaited(ensureRangeLoaded(normalized));
  }

  void goToToday() {
    final today = _dateOnly(DateTime.now());
    switch (state.viewMode) {
      case CalendarViewMode.year:
        state = state.copyWith(focusedYear: today.year);
      case CalendarViewMode.month:
        state = state.copyWith(
          focusedMonth: DateTime(today.year, today.month),
          monthSelectedDate: today,
        );
      case CalendarViewMode.week:
        state = state.copyWith(weekSelectedDate: today);
      case CalendarViewMode.day:
        state = state.copyWith(daySelectedDate: today);
    }
    unawaited(ensureRangeLoaded(today));
  }

  void stepPeriod(int delta) {
    switch (state.viewMode) {
      case CalendarViewMode.day:
        selectDayDate(state.daySelectedDate.add(Duration(days: delta)));
      case CalendarViewMode.week:
        selectWeekDate(state.weekSelectedDate.add(Duration(days: delta * 7)));
      case CalendarViewMode.month:
        final nextMonth = DateTime(
          state.focusedMonth.year,
          state.focusedMonth.month + delta,
          1,
        );
        final lastDay = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
        final clampedDay = state.monthSelectedDate.day.clamp(1, lastDay);
        final nextSelected =
            DateTime(nextMonth.year, nextMonth.month, clampedDay);
        state = state.copyWith(
          focusedMonth: nextMonth,
          monthSelectedDate: nextSelected,
        );
        unawaited(ensureRangeLoaded(nextMonth));
      case CalendarViewMode.year:
        final nextYear = state.focusedYear + delta;
        state = state.copyWith(focusedYear: nextYear);
        unawaited(ensureRangeLoaded(DateTime(nextYear, 1, 1)));
    }
  }

  Future<void> refresh() async {
    await ensureRangeLoaded(state.activeDate, forceRefresh: true);
  }

  Future<void> ensureRangeLoaded(
    DateTime anchor, {
    bool forceRefresh = false,
  }) async {
    final auth = _ref.read(googleAuthProvider);
    if (!auth.isSignedIn || !auth.hasScopes) {
      return;
    }

    // Load full calendar year (+/- 7 days) once so month/week/day transitions
    // inside the year are always instantaneous with cached events.
    final yearStart = DateTime(anchor.year, 1, 1);
    final yearEnd = DateTime(anchor.year, 12, 31);
    final neededStart = yearStart.subtract(const Duration(days: 7));
    final neededEnd = yearEnd.add(const Duration(days: 8));

    if (!forceRefresh &&
        state.loadedStart != null &&
        state.loadedEnd != null &&
        !neededStart.isBefore(state.loadedStart!) &&
        !neededEnd.isAfter(state.loadedEnd!)) {
      return;
    }

    final existing = _inFlightYears[anchor.year];
    if (existing != null) {
      return existing;
    }

    final future = _loadRangeImpl(neededStart, neededEnd, forceRefresh: forceRefresh);
    _inFlightYears[anchor.year] = future;
    try {
      await future;
    } finally {
      if (identical(_inFlightYears[anchor.year], future)) {
        _inFlightYears.remove(anchor.year);
      }
    }
  }

  Future<void> _loadRangeImpl(
    DateTime neededStart,
    DateTime neededEnd, {
    required bool forceRefresh,
  }) async {
    if (!mounted) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final headers =
          await _ref.read(googleAuthProvider.notifier).getAuthHeaders();
      if (!mounted) return;
      if (headers == null) {
        state = state.copyWith(loading: false);
        return;
      }

      // Discover selected calendars if available; fall back gracefully to primary.
      final calendars = await _fetchSelectedCalendars(headers);
      final fetchedAll = <CalendarEventItem>[];

      for (final cal in calendars) {
        final calEvents = await _fetchEventsForCalendar(
          headers: headers,
          calendarId: cal.id,
          calendarName: cal.name,
          fallbackColor: cal.colorValue,
          timeMin: neededStart,
          timeMax: neededEnd,
        );
        fetchedAll.addAll(calEvents);
      }
      if (!mounted) return;

      final merged = forceRefresh
          ? _replaceWindowEvents(state.events, fetchedAll, neededStart, neededEnd)
          : _mergeEvents(state.events, fetchedAll);

      merged.sort((a, b) {
        if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
        final sa = a.start?.millisecondsSinceEpoch ?? 0;
        final sb = b.start?.millisecondsSinceEpoch ?? 0;
        return sa.compareTo(sb);
      });

      final nextStart = state.loadedStart == null || neededStart.isBefore(state.loadedStart!)
          ? neededStart
          : state.loadedStart;
      final nextEnd = state.loadedEnd == null || neededEnd.isAfter(state.loadedEnd!)
          ? neededEnd
          : state.loadedEnd;

      state = state.copyWith(
        events: merged,
        loading: false,
        clearError: true,
        loadedStart: nextStart,
        loadedEnd: nextEnd,
      );

      // Persist up to 200 events near current window for instant startup.
      unawaited(_persistCache(merged));
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: _formatApiError(e),
      );
    }
  }

  Future<List<({String id, String name, int? colorValue})>> _fetchSelectedCalendars(
    Map<String, String> headers,
  ) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://www.googleapis.com/calendar/v3/users/me/calendarList',
        queryParameters: {'minAccessRole': 'reader'},
        options: Options(headers: headers),
      );
      final items = (res.data?['items'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((c) => c['selected'] != false && c['hidden'] != true)
          .take(6)
          .map((c) {
        final id = (c['id'] as String?) ?? 'primary';
        final primary = c['primary'] == true;
        final summary = (c['summaryOverride'] as String?) ??
            (c['summary'] as String?) ??
            (primary ? 'Primary' : id);
        final hex = c['backgroundColor'] as String?;
        return (
          id: id,
          name: summary,
          colorValue: _parseHexColor(hex),
        );
      }).toList();
      if (items.isNotEmpty) return items;
    } catch (_) {}
    return const [
      (id: 'primary', name: 'Primary', colorValue: null),
    ];
  }

  Future<List<CalendarEventItem>> _fetchEventsForCalendar({
    required Map<String, String> headers,
    required String calendarId,
    required String calendarName,
    required int? fallbackColor,
    required DateTime timeMin,
    required DateTime timeMax,
  }) async {
    final encodedId = Uri.encodeComponent(calendarId);
    final collected = <CalendarEventItem>[];
    String? pageToken;

    for (var page = 0; page < 4; page++) {
      final res = await _dio.get<Map<String, dynamic>>(
        'https://www.googleapis.com/calendar/v3/calendars/$encodedId/events',
        queryParameters: {
          'timeMin': _toRfc3339Local(timeMin),
          'timeMax': _toRfc3339Local(timeMax),
          'maxResults': 2500,
          'singleEvents': true,
          'orderBy': 'startTime',
          'pageToken': ?pageToken,
        },
        options: Options(headers: headers),
      );

      final pageItems = (res.data?['items'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .where((ev) => ev['status'] != 'cancelled')
          .map((ev) {
        final startMap = ev['start'] as Map<String, dynamic>?;
        final endMap = ev['end'] as Map<String, dynamic>?;
        final startDtStr = startMap?['dateTime'] as String?;
        final startDateStr = startMap?['date'] as String?;
        final endDtStr = endMap?['dateTime'] as String?;
        final endDateStr = endMap?['date'] as String?;
        final isAllDay = startDtStr == null && startDateStr != null;
        final parsedStart =
            DateTime.tryParse(startDtStr ?? startDateStr ?? '');
        final parsedEnd = DateTime.tryParse(endDtStr ?? endDateStr ?? '');
        final org = ev['organizer'] as Map<String, dynamic>?;

        return CalendarEventItem(
          id: (ev['id'] as String?) ?? '',
          title: (ev['summary'] as String?) ?? '(Untitled)',
          start: parsedStart?.toLocal(),
          end: parsedEnd?.toLocal(),
          isAllDay: isAllDay,
          location: ev['location'] as String?,
          description: ev['description'] as String?,
          organizer:
              (org?['displayName'] as String?) ?? (org?['email'] as String?),
          meetLink: ev['hangoutLink'] as String?,
          htmlLink: ev['htmlLink'] as String?,
          colorValue:
              _eventColorFromId(ev['colorId'] as String?) ?? fallbackColor,
          calendarName: calendarName,
        );
      });

      collected.addAll(pageItems);
      pageToken = res.data?['nextPageToken'] as String?;
      if (pageToken == null || pageToken.isEmpty) break;
    }

    return collected;
  }

  List<CalendarEventItem> _mergeEvents(
    List<CalendarEventItem> base,
    List<CalendarEventItem> incoming,
  ) {
    final map = <String, CalendarEventItem>{};
    for (final ev in base) {
      map[_dedupeKey(ev)] = ev;
    }
    for (final ev in incoming) {
      map[_dedupeKey(ev)] = ev;
    }
    return map.values.toList();
  }

  List<CalendarEventItem> _replaceWindowEvents(
    List<CalendarEventItem> existing,
    List<CalendarEventItem> incoming,
    DateTime winStart,
    DateTime winEnd,
  ) {
    final kept = existing.where((ev) {
      final s = ev.start;
      if (s == null) return false;
      return s.isBefore(winStart) || !s.isBefore(winEnd);
    }).toList();
    return _mergeEvents(kept, incoming);
  }

  String _dedupeKey(CalendarEventItem ev) =>
      '${ev.id}|${ev.start?.millisecondsSinceEpoch ?? 0}';

  Future<void> _persistCache(List<CalendarEventItem> items) async {
    try {
      final encoded = jsonEncode(items.take(1000).map((e) => e.toJson()).toList());
      await _storage.write(key: _cacheKey, value: encoded);
    } catch (_) {}
  }

  String _toRfc3339Local(DateTime dt) {
    final off = dt.timeZoneOffset;
    final sign = off.isNegative ? '-' : '+';
    final absMin = off.inMinutes.abs();
    final hh = (absMin ~/ 60).toString().padLeft(2, '0');
    final mm = (absMin % 60).toString().padLeft(2, '0');
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${p2(dt.month)}-${p2(dt.day)}T'
        '${p2(dt.hour)}:${p2(dt.minute)}:${p2(dt.second)}$sign$hh:$mm';
  }

  int? _parseHexColor(String? hex) {
    if (hex == null || !hex.startsWith('#')) return null;
    final clean = hex.substring(1);
    if (clean.length == 6) {
      return int.tryParse('FF$clean', radix: 16);
    }
    if (clean.length == 8) {
      return int.tryParse(clean, radix: 16);
    }
    return null;
  }

  int? _eventColorFromId(String? colorId) {
    return switch (colorId) {
      '1' => 0xFF7986CB,
      '2' => 0xFF33B679,
      '3' => 0xFF8E24AA,
      '4' => 0xFFE67C73,
      '5' => 0xFFF6BF26,
      '6' => 0xFFF4511E,
      '7' => 0xFF039BE5,
      '8' => 0xFF616161,
      '9' => 0xFF3F51B5,
      '10' => 0xFF0B8043,
      '11' => 0xFFD50000,
      _ => null,
    };
  }

  String _formatApiError(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        final err = data['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return err['message'] as String;
        }
      }
      if (e.response?.statusCode != null) {
        return 'Calendar error (${e.response!.statusCode})';
      }
    }
    return 'Could not load calendar events';
  }

  @override
  void dispose() {
    _dio.close();
    super.dispose();
  }
}

final calendarProvider =
    StateNotifierProvider<CalendarNotifier, CalendarState>((ref) {
  return CalendarNotifier(ref);
});
