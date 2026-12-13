import 'package:intl/intl.dart';

class HourlyForecastItem {
  final DateTime time;
  final double temperature;
  final int humidity;
  final double windSpeed;
  final int precipitationProbability;
  final double? uvIndex;
  final int weatherCode;
  final bool isDay;

  const HourlyForecastItem({
    required this.time,
    required this.temperature,
    required this.humidity,
    required this.windSpeed,
    required this.precipitationProbability,
    this.uvIndex,
    required this.weatherCode,
    required this.isDay,
  });

  String get condition =>
      WeatherInfo.describeCode(weatherCode, isDay: isDay);

  String get hourLabel => DateFormat('HH:mm').format(time);

  bool isOnDate(DateTime day) =>
      time.year == day.year && time.month == day.month && time.day == day.day;

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'temperature': temperature,
        'humidity': humidity,
        'windSpeed': windSpeed,
        'precipitationProbability': precipitationProbability,
        'uvIndex': uvIndex,
        'weatherCode': weatherCode,
        'isDay': isDay,
      };

  factory HourlyForecastItem.fromJson(Map<String, dynamic> json) {
    return HourlyForecastItem(
      time: DateTime.tryParse((json['time'] as String?) ?? '') ?? DateTime.now(),
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
      humidity: (json['humidity'] as num?)?.toInt() ?? 0,
      windSpeed: (json['windSpeed'] as num?)?.toDouble() ?? 0.0,
      precipitationProbability:
          (json['precipitationProbability'] as num?)?.toInt() ?? 0,
      uvIndex: (json['uvIndex'] as num?)?.toDouble(),
      weatherCode: (json['weatherCode'] as num?)?.toInt() ?? 0,
      isDay: (json['isDay'] as bool?) ?? true,
    );
  }
}

class WeatherInfo {
  final String city;
  final double temperature;
  final int humidity;
  final double windSpeed;
  final double? uvIndex;
  final int weatherCode;
  final bool isDay;
  final List<HourlyForecastItem> hourly;

  const WeatherInfo({
    required this.city,
    required this.temperature,
    required this.humidity,
    required this.windSpeed,
    this.uvIndex,
    required this.weatherCode,
    required this.isDay,
    this.hourly = const [],
  });

  bool get hasValidWeather => city.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'city': city,
        'temperature': temperature,
        'humidity': humidity,
        'windSpeed': windSpeed,
        'uvIndex': uvIndex,
        'weatherCode': weatherCode,
        'isDay': isDay,
        'hourly': hourly.map((h) => h.toJson()).toList(),
      };

  factory WeatherInfo.fromJson(Map<String, dynamic> json) {
    final rawHourly = json['hourly'];
    final hourly = rawHourly is List
        ? rawHourly
            .whereType<Map<String, dynamic>>()
            .map(HourlyForecastItem.fromJson)
            .toList()
        : <HourlyForecastItem>[];
    return WeatherInfo(
      city: (json['city'] as String?) ?? '',
      temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
      humidity: (json['humidity'] as num?)?.toInt() ?? 0,
      windSpeed: (json['windSpeed'] as num?)?.toDouble() ?? 0.0,
      uvIndex: (json['uvIndex'] as num?)?.toDouble(),
      weatherCode: (json['weatherCode'] as num?)?.toInt() ?? 0,
      isDay: (json['isDay'] as bool?) ?? true,
      hourly: hourly,
    );
  }

  String get uvLevel => uvLevelFor(uvIndex);

  static String uvLevelFor(double? uv) {
    if (uv == null) return '--';
    if (uv < 3) return 'Low';
    if (uv < 6) return 'Mod';
    if (uv < 8) return 'High';
    if (uv < 11) return 'V.High';
    return 'Ext';
  }

  String get condition => describeCode(weatherCode, isDay: isDay);

  static String describeCode(int weatherCode, {bool isDay = true}) {
    if (weatherCode == 0) return isDay ? 'Clear sky' : 'Clear night';
    if (weatherCode <= 3) return 'Partly cloudy';
    if (weatherCode == 45 || weatherCode == 48) return 'Foggy';
    if ((weatherCode >= 51 && weatherCode <= 67) ||
        (weatherCode >= 80 && weatherCode <= 82)) {
      return 'Rain';
    }
    if ((weatherCode >= 71 && weatherCode <= 77) ||
        weatherCode == 85 ||
        weatherCode == 86) {
      return 'Snow';
    }
    if (weatherCode >= 95) return 'Storm';
    return 'Cloudy';
  }
}

class DailyQuote {
  final String text;
  final String author;

  const DailyQuote({required this.text, required this.author});
}

enum EventLifecycle { ongoing, upcoming, ended, allDay }

class CalendarEventItem {
  final String id;
  final String title;
  final DateTime? start;
  final DateTime? end;
  final bool isAllDay;
  final String? location;
  final String? description;
  final String? organizer;
  final String? meetLink;
  final String? htmlLink;
  final int? colorValue;
  final String? calendarName;

  const CalendarEventItem({
    required this.id,
    required this.title,
    this.start,
    this.end,
    this.isAllDay = false,
    this.location,
    this.description,
    this.organizer,
    this.meetLink,
    this.htmlLink,
    this.colorValue,
    this.calendarName,
  });

  EventLifecycle lifecycleAt(DateTime now) {
    if (isAllDay) return EventLifecycle.allDay;
    if (start == null) return EventLifecycle.upcoming;
    if (now.isBefore(start!)) return EventLifecycle.upcoming;
    if (end != null && now.isAfter(end!)) return EventLifecycle.ended;
    return EventLifecycle.ongoing;
  }

  bool occursOnDate(DateTime day) {
    final dayStart = DateTime(day.year, day.month, day.day);
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    final s = start;
    if (s == null) return false;
    final e = end;
    if (isAllDay) {
      final effectiveEnd = e ?? s.add(const Duration(days: 1));
      return s.isBefore(dayEnd) && effectiveEnd.isAfter(dayStart);
    }
    final startsToday = !s.isBefore(dayStart) && s.isBefore(dayEnd);
    final ongoingIntoToday =
        s.isBefore(dayStart) && e != null && e.isAfter(dayStart);
    return startsToday || ongoingIntoToday;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start?.toIso8601String(),
        'end': end?.toIso8601String(),
        'isAllDay': isAllDay,
        'location': location,
        'description': description,
        'organizer': organizer,
        'meetLink': meetLink,
        'htmlLink': htmlLink,
        if (colorValue != null) 'colorValue': colorValue,
        if (calendarName != null) 'calendarName': calendarName,
      };

  factory CalendarEventItem.fromJson(Map<String, dynamic> json) {
    return CalendarEventItem(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '(Untitled)',
      start: json['start'] != null
          ? DateTime.tryParse(json['start'] as String)
          : null,
      end: json['end'] != null ? DateTime.tryParse(json['end'] as String) : null,
      isAllDay: (json['isAllDay'] as bool?) ?? false,
      location: json['location'] as String?,
      description: json['description'] as String?,
      organizer: json['organizer'] as String?,
      meetLink: json['meetLink'] as String?,
      htmlLink: json['htmlLink'] as String?,
      colorValue: json['colorValue'] as int?,
      calendarName: json['calendarName'] as String?,
    );
  }
}

class GmailMessageItem {
  final String id;
  final String? threadId;
  final String subject;
  final String from;
  final String snippet;
  final String dateLabel;
  final bool isUnread;

  const GmailMessageItem({
    required this.id,
    this.threadId,
    required this.subject,
    required this.from,
    required this.snippet,
    required this.dateLabel,
    this.isUnread = false,
  });

  String openUrl({String? accountEmail}) {
    final tid = threadId;
    final targetId = (tid != null && tid.isNotEmpty) ? tid : id;
    if (accountEmail != null && accountEmail.isNotEmpty) {
      return 'https://mail.google.com/mail/?authuser=${Uri.encodeQueryComponent(accountEmail)}#inbox/$targetId';
    }
    return 'https://mail.google.com/mail/u/0/#inbox/$targetId';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'threadId': threadId,
        'subject': subject,
        'from': from,
        'snippet': snippet,
        'dateLabel': dateLabel,
        'isUnread': isUnread,
      };

  factory GmailMessageItem.fromJson(Map<String, dynamic> json) {
    return GmailMessageItem(
      id: (json['id'] as String?) ?? '',
      threadId: json['threadId'] as String?,
      subject: (json['subject'] as String?) ?? '(No subject)',
      from: (json['from'] as String?) ?? 'Unknown',
      snippet: (json['snippet'] as String?) ?? '',
      dateLabel: (json['dateLabel'] as String?) ?? '',
      isUnread: (json['isUnread'] as bool?) ?? false,
    );
  }
}
