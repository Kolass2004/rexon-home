import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/providers/settings_provider.dart';
import 'package:rexon_home/src/core/services/home_widget_bridge.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/google_auth_provider.dart';
import 'package:rexon_home/src/features/home/services/background_sync_service.dart';

class HomeState {
  final String city;
  final WeatherInfo? weather;
  final bool loadingWeather;
  final String? weatherError;
  final DailyQuote quote;
  final bool loadingQuote;
  final List<CalendarEventItem> events;
  final bool loadingEvents;
  final String? eventsError;
  final List<GmailMessageItem> mails;
  final bool loadingMails;
  final String? mailsError;

  const HomeState({
    this.city = 'Silukuvarpatty',
    this.weather,
    this.loadingWeather = false,
    this.weatherError,
    this.quote = const DailyQuote(
      text: 'Simplicity is prerequisite for reliability.',
      author: 'Edsger W. Dijkstra',
    ),
    this.loadingQuote = false,
    this.events = const [],
    this.loadingEvents = false,
    this.eventsError,
    this.mails = const [],
    this.loadingMails = false,
    this.mailsError,
  });

  HomeState copyWith({
    String? city,
    WeatherInfo? weather,
    bool? loadingWeather,
    String? weatherError,
    bool clearWeatherError = false,
    DailyQuote? quote,
    bool? loadingQuote,
    List<CalendarEventItem>? events,
    bool? loadingEvents,
    String? eventsError,
    bool clearEventsError = false,
    List<GmailMessageItem>? mails,
    bool? loadingMails,
    String? mailsError,
    bool clearMailsError = false,
  }) {
    return HomeState(
      city: city ?? this.city,
      weather: weather ?? this.weather,
      loadingWeather: loadingWeather ?? this.loadingWeather,
      weatherError:
          clearWeatherError ? null : (weatherError ?? this.weatherError),
      quote: quote ?? this.quote,
      loadingQuote: loadingQuote ?? this.loadingQuote,
      events: events ?? this.events,
      loadingEvents: loadingEvents ?? this.loadingEvents,
      eventsError: clearEventsError ? null : (eventsError ?? this.eventsError),
      mails: mails ?? this.mails,
      loadingMails: loadingMails ?? this.loadingMails,
      mailsError: clearMailsError ? null : (mailsError ?? this.mailsError),
    );
  }
}

class HomeNotifier extends StateNotifier<HomeState> {
  static const _storage = FlutterSecureStorage();
  static const _cityKey = 'rexon_home_weather_city';
  static const _feedCacheKey = 'rexon_home_feed_cache_v1';

  static const _fallbackQuotes = <DailyQuote>[
    DailyQuote(
      text: 'Simplicity is prerequisite for reliability.',
      author: 'Edsger W. Dijkstra',
    ),
    DailyQuote(
      text: 'Make it work, make it right, make it fast.',
      author: 'Kent Beck',
    ),
    DailyQuote(
      text: 'Perfection is achieved not when there is nothing more to add, but when there is nothing left to take away.',
      author: 'Antoine de Saint-Exupery',
    ),
    DailyQuote(
      text: 'Talk is cheap. Show me the code.',
      author: 'Linus Torvalds',
    ),
    DailyQuote(
      text: 'First, solve the problem. Then, write the code.',
      author: 'John Johnson',
    ),
  ];

  final Ref _ref;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 8),
  ));
  Timer? _fgSyncTimer;
  bool _seededSync = false;
  List<String> _lastRawMailIds = const [];
  Future<void>? _inFlightGoogleFetch;

  HomeNotifier(this._ref) : super(HomeState(quote: _dailyFallback())) {
    _bootstrap();
    _fgSyncTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      fetchGoogleData(triggerBackgroundAlerts: true);
      _ref.read(blogsProvider.notifier).fetchBlogs();
    });
  }

  static DailyQuote _dailyFallback() {
    final dayOfYear = DateTime.now().difference(DateTime(DateTime.now().year)).inDays;
    return _fallbackQuotes[dayOfYear % _fallbackQuotes.length];
  }

  static String _dayKey(DateTime dt) => '${dt.year}-${dt.month}-${dt.day}';

  Future<void> _loadCache() async {
    try {
      final raw = await _storage.read(key: _feedCacheKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;

      final now = DateTime.now();
      WeatherInfo? cachedWeather;
      final wxJson = decoded['weather'];
      if (wxJson is Map<String, dynamic>) {
        cachedWeather = WeatherInfo.fromJson(wxJson);
      }

      List<CalendarEventItem>? cachedEvents;
      List<GmailMessageItem>? cachedMails;
      if (decoded['day'] == _dayKey(now)) {
        final rawEvents = decoded['events'];
        if (rawEvents is List) {
          cachedEvents = rawEvents
              .whereType<Map<String, dynamic>>()
              .map(CalendarEventItem.fromJson)
              .where((ev) => ev.occursOnDate(now))
              .toList();
        }
        final rawMails = decoded['mails'];
        if (rawMails is List) {
          cachedMails = rawMails
              .whereType<Map<String, dynamic>>()
              .map(GmailMessageItem.fromJson)
              .take(5)
              .toList();
        }
      }

      if (!mounted) return;
      state = state.copyWith(
        weather: cachedWeather,
        events: cachedEvents,
        mails: cachedMails,
      );
      unawaited(HomeWidgetBridge.updateWeather(
        cachedWeather,
        city: state.city,
      ));
      if (cachedEvents != null) {
        unawaited(HomeWidgetBridge.updateCalendar(cachedEvents));
      }
    } catch (_) {}
  }

  Future<void> _saveCache() async {
    try {
      await _storage.write(
        key: _feedCacheKey,
        value: jsonEncode({
          'day': _dayKey(DateTime.now()),
          'weather': state.weather?.toJson(),
          'events': state.events.map((e) => e.toJson()).toList(),
          'mails': state.mails.map((m) => m.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> _bootstrap() async {
    try {
      final savedCity = await _storage.read(key: _cityKey);
      if (savedCity != null && savedCity.trim().isNotEmpty) {
        state = state.copyWith(city: savedCity.trim());
      }
    } catch (_) {}

    await _loadCache();
    await syncBackgroundConfig();
    await refreshAll();
  }

  Future<void> refreshAll() async {
    await Future.wait([
      fetchWeather(),
      fetchQuote(),
      fetchGoogleData(),
    ]);
  }

  Future<void> setCity(String city) async {
    final trimmed = city.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(city: trimmed);
    try {
      await _storage.write(key: _cityKey, value: trimmed);
    } catch (_) {}
    await fetchWeather();
  }

  static const _defaultCity = 'Silukuvarpatty';
  static const _defaultLat = 10.155028;
  static const _defaultLon = 77.883111;

  Future<void> fetchWeather() async {
    state = state.copyWith(loadingWeather: true, clearWeatherError: true);
    try {
      final double lat;
      final double lon;
      final String label;

      if (state.city.trim().toLowerCase() == _defaultCity.toLowerCase()) {
        lat = _defaultLat;
        lon = _defaultLon;
        label = _defaultCity;
      } else {
        final geoRes = await _dio.get<Map<String, dynamic>>(
          'https://geocoding-api.open-meteo.com/v1/search',
          queryParameters: {'name': state.city, 'count': 1, 'language': 'en'},
        );
        final hit = (geoRes.data?['results'] as List<dynamic>?)?.firstOrNull
            as Map<String, dynamic>?;
        if (hit == null) {
          throw Exception('City "${state.city}" not found');
        }

        lat = (hit['latitude'] as num).toDouble();
        lon = (hit['longitude'] as num).toDouble();
        label = [hit['name'], hit['country_code']]
            .where((e) => e != null && e.toString().isNotEmpty)
            .join(', ');
      }

      final wxRes = await _dio.get<Map<String, dynamic>>(
        'https://api.open-meteo.com/v1/forecast',
        queryParameters: {
          'latitude': lat,
          'longitude': lon,
          'current':
              'temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,uv_index,is_day',
          'hourly':
              'temperature_2m,relative_humidity_2m,precipitation_probability,weather_code,wind_speed_10m,uv_index,is_day',
          'forecast_days': 2,
          'timezone': 'auto',
        },
      );
      final cur = wxRes.data?['current'] as Map<String, dynamic>?;
      if (cur == null) throw Exception('Weather unavailable');

      final hourlyList = _parseHourlyForecast(
        wxRes.data?['hourly'] as Map<String, dynamic>?,
      );

      state = state.copyWith(
        weather: WeatherInfo(
          city: label.isEmpty ? state.city : label,
          temperature: (cur['temperature_2m'] as num?)?.toDouble() ?? 0.0,
          humidity: (cur['relative_humidity_2m'] as num?)?.toInt() ?? 0,
          windSpeed: (cur['wind_speed_10m'] as num?)?.toDouble() ?? 0.0,
          uvIndex: (cur['uv_index'] as num?)?.toDouble() ?? 0.0,
          weatherCode: (cur['weather_code'] as num?)?.toInt() ?? 0,
          isDay: cur['is_day'] == 1,
          hourly: hourlyList,
        ),
        loadingWeather: false,
        clearWeatherError: true,
      );
      await _saveCache();
      unawaited(HomeWidgetBridge.updateWeather(
        state.weather,
        city: state.city,
        lat: lat,
        lon: lon,
      ));
    } catch (e) {
      state = state.copyWith(
        loadingWeather: false,
        weatherError: e.toString(),
      );
    }
  }

  List<HourlyForecastItem> _parseHourlyForecast(Map<String, dynamic>? hourly) {
    if (hourly == null) return const [];
    final times = hourly['time'] as List<dynamic>?;
    if (times == null || times.isEmpty) return const [];
    final temps = hourly['temperature_2m'] as List<dynamic>? ?? const [];
    final hums = hourly['relative_humidity_2m'] as List<dynamic>? ?? const [];
    final probs =
        hourly['precipitation_probability'] as List<dynamic>? ?? const [];
    final codes = hourly['weather_code'] as List<dynamic>? ?? const [];
    final winds = hourly['wind_speed_10m'] as List<dynamic>? ?? const [];
    final uvs = hourly['uv_index'] as List<dynamic>? ?? const [];
    final days = hourly['is_day'] as List<dynamic>? ?? const [];

    num? numAt(List<dynamic> list, int i) {
      if (i >= list.length) return null;
      final v = list[i];
      return v is num ? v : null;
    }

    final result = <HourlyForecastItem>[];
    for (var i = 0; i < times.length; i++) {
      final rawTime = times[i]?.toString();
      final parsedTime = rawTime != null ? DateTime.tryParse(rawTime) : null;
      if (parsedTime == null) continue;
      result.add(HourlyForecastItem(
        time: parsedTime,
        temperature: numAt(temps, i)?.toDouble() ?? 0.0,
        humidity: numAt(hums, i)?.toInt() ?? 0,
        precipitationProbability: numAt(probs, i)?.toInt() ?? 0,
        weatherCode: numAt(codes, i)?.toInt() ?? 0,
        windSpeed: numAt(winds, i)?.toDouble() ?? 0.0,
        uvIndex: numAt(uvs, i)?.toDouble(),
        isDay: (numAt(days, i)?.toInt() ?? 1) == 1,
      ));
    }
    return result;
  }

  Future<void> fetchQuote() async {
    state = state.copyWith(loadingQuote: true);
    try {
      final res = await _dio.get<List<dynamic>>('https://zenquotes.io/api/today');
      final first = res.data?.firstOrNull as Map<String, dynamic>?;
      final q = first?['q'] as String?;
      final a = first?['a'] as String?;
      if (q != null && q.isNotEmpty) {
        state = state.copyWith(
          quote: DailyQuote(text: q, author: a ?? 'Unknown'),
          loadingQuote: false,
        );
        return;
      }
    } catch (_) {}

    state = state.copyWith(
      quote: _dailyFallback(),
      loadingQuote: false,
    );
  }

  Future<void> syncBackgroundConfig() async {
    final authState = _ref.read(googleAuthProvider);
    if (authState.isRestoring) return;
    final bgEnabled = _ref.read(settingsProvider.select((s) => s.bgSyncEnabled));
    final email =
        (authState.isSignedIn && authState.hasScopes)
            ? authState.effectiveEmail
            : null;
    if (bgEnabled) {
      await BackgroundSyncService.requestNotificationPermission();
    }
    await BackgroundSyncService.configure(
      email: email,
      enabled: bgEnabled,
    );
  }

  Future<void> fetchGoogleData({bool triggerBackgroundAlerts = false}) {
    final existing = _inFlightGoogleFetch;
    if (existing != null) return existing;
    final future = _fetchGoogleDataImpl(
      triggerBackgroundAlerts: triggerBackgroundAlerts,
    );
    _inFlightGoogleFetch = future;
    future.whenComplete(() {
      if (identical(_inFlightGoogleFetch, future)) {
        _inFlightGoogleFetch = null;
      }
    });
    return future;
  }

  Future<void> _fetchGoogleDataImpl({bool triggerBackgroundAlerts = false}) async {
    final authState = _ref.read(googleAuthProvider);
    final bgEnabled = _ref.read(settingsProvider.select((s) => s.bgSyncEnabled));
    if (authState.isRestoring || !mounted) {
      return;
    }
    if (!authState.isSignedIn || !authState.hasScopes) {
      _seededSync = false;
      state = state.copyWith(
        events: const [],
        mails: const [],
        clearEventsError: true,
        clearMailsError: true,
      );
      if (!authState.isSignedIn) {
        await _saveCache();
      }
      return;
    }

    final headers = await _ref.read(googleAuthProvider.notifier).getAuthHeaders();
    if (headers == null || !mounted) return;

    await Future.wait([
      _fetchCalendarEvents(headers),
      _fetchRecentMails(headers),
    ]);
    await _saveCache();
    unawaited(HomeWidgetBridge.updateCalendar(state.events));

    if (!_seededSync) {
      _seededSync = true;
      final now = DateTime.now();
      final mailIds = _lastRawMailIds.isNotEmpty
          ? _lastRawMailIds
          : state.mails.map((m) => m.id).where((id) => id.isNotEmpty).toList();
      final endedKeys = state.events
          .where((ev) =>
              ev.start != null &&
              ev.lifecycleAt(now) == EventLifecycle.ended)
          .map((ev) => 'ended_${ev.id}_${ev.start!.millisecondsSinceEpoch}')
          .toList();
      await BackgroundSyncService.configure(
        email: authState.effectiveEmail,
        enabled: bgEnabled,
        seedMailIds: mailIds,
        seedEndedEventKeys: endedKeys,
      );
      if (bgEnabled) {
        await BackgroundSyncService.syncNow();
      }
    } else if (triggerBackgroundAlerts && bgEnabled) {
      await BackgroundSyncService.syncNow();
    }
  }

  String _extractGoogleApiError(Object e, String fallback) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        final err = data['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return '${e.response?.statusCode ?? ''}: ${err['message']}';
        }
      }
      if (e.response?.statusCode != null) {
        return 'HTTP ${e.response!.statusCode}: ${e.message ?? fallback}';
      }
    }
    return fallback;
  }

  String _decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    var out = input
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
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

  Future<void> _fetchCalendarEvents(Map<String, String> headers) async {
    state = state.copyWith(loadingEvents: true, clearEventsError: true);
    try {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      final startOfTomorrow = DateTime(now.year, now.month, now.day + 1);
      final res = await _dio.get<Map<String, dynamic>>(
        'https://www.googleapis.com/calendar/v3/calendars/primary/events',
        queryParameters: {
          'timeMin': _toRfc3339Local(startOfToday),
          'timeMax': _toRfc3339Local(startOfTomorrow),
          'maxResults': 50,
          'singleEvents': true,
          'orderBy': 'startTime',
        },
        options: Options(headers: headers),
      );

      final items = (res.data?['items'] as List<dynamic>? ?? [])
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
            final parsedStart = DateTime.tryParse(startDtStr ?? startDateStr ?? '');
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
            );
          })
          .where((item) => item.occursOnDate(now))
          .toList();

      state = state.copyWith(
        events: items,
        loadingEvents: false,
        clearEventsError: true,
      );
    } catch (e) {
      state = state.copyWith(
        loadingEvents: false,
        eventsError: _extractGoogleApiError(e, 'Calendar unavailable'),
      );
    }
  }

  Future<void> _fetchRecentMails(Map<String, String> headers) async {
    state = state.copyWith(loadingMails: true, clearMailsError: true);
    try {
      final now = DateTime.now();
      final startOfToday = DateTime(now.year, now.month, now.day);
      final afterSeconds = startOfToday.millisecondsSinceEpoch ~/ 1000;

      final listRes = await _dio.get<Map<String, dynamic>>(
        'https://www.googleapis.com/gmail/v1/users/me/messages',
        queryParameters: {
          'maxResults': 10,
          'q': 'in:inbox after:$afterSeconds',
        },
        options: Options(headers: headers),
      );
      final rawIds = (listRes.data?['messages'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map((m) => m['id'] as String?)
          .whereType<String>()
          .toList();
      _lastRawMailIds = rawIds;

      final details = await Future.wait(rawIds.map((id) async {
        final msgRes = await _dio.get<Map<String, dynamic>>(
          'https://www.googleapis.com/gmail/v1/users/me/messages/$id?format=metadata&metadataHeaders=Subject&metadataHeaders=From&metadataHeaders=Date',
          options: Options(headers: headers),
        );
        final data = msgRes.data ?? {};
        final payload = data['payload'] as Map<String, dynamic>?;
        final hdrs = (payload?['headers'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>();

        String headerVal(String name) {
          for (final h in hdrs) {
            if ((h['name'] as String?)?.toLowerCase() == name.toLowerCase()) {
              return (h['value'] as String?) ?? '';
            }
          }
          return '';
        }

        final fromRaw = headerVal('From').trim();
        final subject = headerVal('Subject').isEmpty
            ? '(No subject)'
            : headerVal('Subject');
        final internalMs = int.tryParse('${data['internalDate'] ?? ''}');
        final receivedAt = internalMs != null
            ? DateTime.fromMillisecondsSinceEpoch(internalMs).toLocal()
            : null;
        final dateLabel =
            receivedAt != null ? DateFormat('HH:mm').format(receivedAt) : '';
        final labels = (data['labelIds'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
        final rawSnippet = (data['snippet'] as String?) ?? '';

        return (
          receivedAt: receivedAt,
          item: GmailMessageItem(
            id: id,
            threadId: (data['threadId'] as String?) ?? '',
            subject: subject,
            from: fromRaw.isEmpty ? 'Unknown' : fromRaw,
            snippet: _decodeHtmlEntities(rawSnippet),
            dateLabel: dateLabel,
            isUnread: labels.contains('UNREAD'),
          ),
        );
      }));

      final todayMails = details
          .where((e) =>
              e.receivedAt == null || !e.receivedAt!.isBefore(startOfToday))
          .take(5)
          .map((e) => e.item)
          .toList();

      state = state.copyWith(
        mails: todayMails,
        loadingMails: false,
        clearMailsError: true,
      );
    } catch (e) {
      state = state.copyWith(
        loadingMails: false,
        mailsError: _extractGoogleApiError(e, 'Gmail unavailable'),
      );
    }
  }

  @override
  void dispose() {
    _fgSyncTimer?.cancel();
    _dio.close();
    super.dispose();
  }
}

final homeProvider = StateNotifierProvider<HomeNotifier, HomeState>((ref) {
  final notifier = HomeNotifier(ref);
  ref.listen<GoogleAuthState>(googleAuthProvider, (prev, next) {
    if (prev?.isSignedIn != next.isSignedIn ||
        prev?.hasScopes != next.hasScopes) {
      notifier.syncBackgroundConfig();
      notifier.fetchGoogleData();
    }
  });
  ref.listen<bool>(settingsProvider.select((s) => s.bgSyncEnabled), (prev, next) {
    if (prev != next) {
      notifier.syncBackgroundConfig();
    }
  });
  return notifier;
});

