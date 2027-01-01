import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/features/hermes/models/hermes_models.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';

class WidgetRouteRequest {
  final String route;
  final String sessionId;
  final bool newChat;
  final String mailId;
  final String mailThreadId;
  final String mailFrom;
  final String mailSubject;
  final String mailSnippet;

  const WidgetRouteRequest({
    required this.route,
    this.sessionId = '',
    this.newChat = false,
    this.mailId = '',
    this.mailThreadId = '',
    this.mailFrom = '',
    this.mailSubject = '',
    this.mailSnippet = '',
  });

  factory WidgetRouteRequest.fromDynamic(dynamic raw) {
    if (raw is Map) {
      return WidgetRouteRequest(
        route: (raw['route'] as String?) ?? '',
        sessionId: (raw['sessionId'] as String?) ?? '',
        newChat: raw['newChat'] == true,
        mailId: (raw['mailId'] as String?) ?? '',
        mailThreadId: (raw['mailThreadId'] as String?) ?? '',
        mailFrom: (raw['mailFrom'] as String?) ?? '',
        mailSubject: (raw['mailSubject'] as String?) ?? '',
        mailSnippet: (raw['mailSnippet'] as String?) ?? '',
      );
    }
    return const WidgetRouteRequest(route: '');
  }
}

class HomeWidgetBridge {
  HomeWidgetBridge._();

  static const _channel = MethodChannel('rexon_home/widgets');

  static Future<void> updateWeather(
    WeatherInfo? w, {
    required String city,
    double? lat,
    double? lon,
  }) async {
    if (!Platform.isAndroid || w == null) return;
    final now = DateTime.now();
    final hourFloor = DateTime(now.year, now.month, now.day, now.hour);
    final upcoming = w.hourly
        .where((h) => !h.time.isBefore(hourFloor))
        .take(8)
        .map((h) {
      final isNow = h.time.year == now.year &&
          h.time.month == now.month &&
          h.time.day == now.day &&
          h.time.hour == now.hour;
      final label = isNow
          ? 'Now'
          : (h.time.hour == 0
              ? DateFormat('dd/MM').format(h.time)
              : h.hourLabel);
      return {
        'label': label,
        'temp': h.temperature,
        'code': h.weatherCode,
        'isDay': h.isDay,
        'wind': h.windSpeed,
        'rain': h.precipitationProbability,
      };
    }).toList();

    final payload = {
      'city': w.city.isNotEmpty ? w.city : city,
      'temp': w.temperature,
      'humidity': w.humidity,
      'wind': w.windSpeed,
      'uv': w.uvIndex ?? 0.0,
      'code': w.weatherCode,
      'isDay': w.isDay,
      'hourly': upcoming,
      'updatedAt': DateFormat('HH:mm').format(now),
    };

    try {
      await _channel.invokeMethod('updateWeather', {
        'json': jsonEncode(payload),
        'lat': lat,
        'lon': lon,
        'city': city,
      });
    } catch (_) {}
  }

  static Future<void> updateStatus(
    ApiStatusPayload? payload, {
    String? error,
    DateTime? lastRefreshed,
  }) async {
    if (!Platform.isAndroid) return;
    final when = lastRefreshed ?? DateTime.now();
    final nowLabel = DateFormat('HH:mm').format(when);

    Map<String, dynamic> body;
    if (payload == null) {
      body = {
        'online': false,
        'available': 0,
        'total': 0,
        'label': error ?? 'Server Down',
        'cpuPercent': '--',
        'ramPercent': '--',
        'diskPercent': '--',
        'cpuTemp': '--',
        'services': const <Map<String, dynamic>>[],
        'updatedAt': nowLabel,
      };
    } else {
      final sys = payload.system;
      final cpuStr = sys != null ? '${sys.cpuPercent.round()}%' : '--';
      final ramStr = sys?.ram != null ? '${sys!.ram!.percent.round()}%' : '--';
      final diskStr = sys?.disk != null ? '${sys!.disk!.percent.round()}%' : '--';
      final tempStr = sys?.cpuTemp ?? sys?.temperature ?? '--';
      body = {
        'online': payload.availableCount > 0 || payload.services.isEmpty,
        'available': payload.availableCount,
        'total': payload.services.length,
        'label': payload.globalLabel,
        'cpuPercent': cpuStr,
        'ramPercent': ramStr,
        'diskPercent': diskStr,
        'cpuTemp': tempStr,
        'services': payload.services
            .take(6)
            .map((s) => {'name': s.description, 'ok': s.isOperational})
            .toList(),
        'updatedAt': nowLabel,
      };
    }

    try {
      await _channel.invokeMethod('updateStatus', {
        'json': jsonEncode(body),
      });
    } catch (_) {}
  }

  static Future<void> configureStatusUrl(String url) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('configureStatusUrl', {'url': url});
    } catch (_) {}
  }

  static Future<void> updateHermes(
    List<HermesSession> sessions, {
    required String model,
  }) async {
    if (!Platform.isAndroid) return;
    final chatsFirst = [
      ...sessions.where((s) => !s.isCron && s.messages.isNotEmpty),
      ...sessions.where((s) => s.isCron && s.messages.isNotEmpty),
    ];
    final top = chatsFirst.firstOrNull;
    final topPreview = top != null && top.messages.isNotEmpty
        ? top.messages.last.text.trim().replaceAll(RegExp(r'\s+'), ' ')
        : 'Text, voice, image & files supported';

    final list = chatsFirst.take(4).map((s) {
      final preview = s.messages.isNotEmpty
          ? s.messages.last.text.trim().replaceAll(RegExp(r'\s+'), ' ')
          : '';
      return {
        'id': s.id,
        'title': s.title,
        'preview': preview.length > 90 ? '${preview.substring(0, 87)}...' : preview,
        'isCron': s.isCron,
        'msgCount': s.messages.length,
        'timeLabel': s.updatedLabel,
      };
    }).toList();

    final body = {
      'model': model,
      'latestSessionId': top?.id ?? '',
      'latestTitle': top?.title ?? 'Ask Hermes Agent',
      'latestPreview': topPreview.length > 140
          ? '${topPreview.substring(0, 137)}...'
          : topPreview,
      'sessions': list,
    };

    try {
      await _channel.invokeMethod('updateHermes', {
        'json': jsonEncode(body),
      });
    } catch (_) {}
  }

  static Future<void> updateCalendar(List<CalendarEventItem> events) async {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    final todayStr = DateFormat('EEE, MMM d').format(now).toUpperCase();

    final formatted = events.map((ev) {
      final life = ev.lifecycleAt(now);
      final status = switch (life) {
        EventLifecycle.ongoing => 'ONGOING',
        EventLifecycle.upcoming => 'UPCOMING',
        EventLifecycle.ended => 'ENDED',
        EventLifecycle.allDay => 'ALL DAY',
      };
      String timeRange;
      if (ev.isAllDay) {
        timeRange = 'ALL DAY';
      } else if (ev.start != null && ev.end != null) {
        timeRange =
            '${DateFormat('HH:mm').format(ev.start!)}-${DateFormat('HH:mm').format(ev.end!)}';
      } else if (ev.start != null) {
        timeRange = DateFormat('HH:mm').format(ev.start!);
      } else {
        timeRange = '';
      }
      return {
        'title': ev.title,
        'timeRange': timeRange,
        'status': status,
        'location': ev.location ?? '',
      };
    }).toList();

    final activeNext = events.firstWhere(
      (e) {
        final l = e.lifecycleAt(now);
        return l == EventLifecycle.ongoing || l == EventLifecycle.upcoming;
      },
      orElse: () => events.isNotEmpty
          ? events.first
          : const CalendarEventItem(id: '', title: 'No events today'),
    );

    final nextTime = activeNext.id.isEmpty
        ? '$todayStr • FREE'
        : (activeNext.isAllDay
            ? 'ALL DAY'
            : (activeNext.start != null
                ? DateFormat('HH:mm').format(activeNext.start!)
                : todayStr));

    final body = {
      'dateLabel': todayStr,
      'totalCount': events.length,
      'nextTitle': activeNext.title,
      'nextMeta': '$nextTime • ${events.length} TODAY',
      'events': formatted.take(6).toList(),
    };

    try {
      await _channel.invokeMethod('updateCalendar', {
        'json': jsonEncode(body),
      });
    } catch (_) {}
  }

  static Future<WidgetRouteRequest?> getInitialRoute() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getInitialWidgetRoute');
      if (raw == null) return null;
      final req = WidgetRouteRequest.fromDynamic(raw);
      return req.route.isNotEmpty ? req : null;
    } catch (_) {
      return null;
    }
  }

  static void listenRoute(void Function(WidgetRouteRequest req) onRoute) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openWidgetRoute') {
        final req = WidgetRouteRequest.fromDynamic(call.arguments);
        if (req.route.isNotEmpty) {
          onRoute(req);
        }
      }
    });
  }
}

