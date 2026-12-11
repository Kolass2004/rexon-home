import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/home/models/home_models.dart';
import 'package:rexon_home/src/features/home/providers/home_provider.dart';

({IconData icon, Color color}) weatherVisualFor(int code, bool isDay) {
  if (code == 0) {
    return isDay
        ? (icon: Icons.wb_sunny_rounded, color: const Color(0xFFF59E0B))
        : (icon: Icons.nightlight_rounded, color: const Color(0xFFFBBF24));
  }
  if (code <= 3) {
    return isDay
        ? (icon: Icons.cloud_queue_rounded, color: const Color(0xFF4A90E2))
        : (icon: Icons.nights_stay_rounded, color: const Color(0xFF8AB4F8));
  }
  if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) {
    return (icon: Icons.grain_rounded, color: const Color(0xFF38BDF8));
  }
  if (code >= 95) {
    return (icon: Icons.thunderstorm_rounded, color: const Color(0xFFF59E0B));
  }
  return (icon: Icons.cloud_rounded, color: const Color(0xFF7B8FA6));
}

Color uvColorFor(double? uv, {RexonColors? rx}) {
  if (uv == null) return rx?.textMuted ?? AppTheme.textMuted;
  if (uv < 3) return rx?.success ?? AppTheme.successGreen;
  if (uv < 8) return rx?.warning ?? AppTheme.warningAmber;
  return rx?.danger ?? AppTheme.errorRed;
}

enum _ForecastScope { upcoming, today, tomorrow }

class WeatherForecastScreen extends ConsumerStatefulWidget {
  const WeatherForecastScreen({super.key});

  @override
  ConsumerState<WeatherForecastScreen> createState() =>
      _WeatherForecastScreenState();
}

class _WeatherForecastScreenState extends ConsumerState<WeatherForecastScreen> {
  _ForecastScope _scope = _ForecastScope.upcoming;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      final w = ref.read(homeProvider).weather;
      if (w == null || w.hourly.isEmpty) {
        ref.read(homeProvider.notifier).fetchWeather();
      }
    });
  }

  List<HourlyForecastItem> _hoursForScope(
    List<HourlyForecastItem> all,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final currentHourFloor = DateTime(now.year, now.month, now.day, now.hour);

    return switch (_scope) {
      _ForecastScope.upcoming => all
          .where((h) => !h.time.isBefore(currentHourFloor))
          .toList(),
      _ForecastScope.today => all.where((h) => h.isOnDate(today)).toList(),
      _ForecastScope.tomorrow =>
        all.where((h) => h.isOnDate(tomorrow)).toList(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(homeProvider);
    final rx = context.rx;
    final weather = home.weather;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));

    final allHours = weather?.hourly ?? const <HourlyForecastItem>[];
    final todayHours = allHours.where((h) => h.isOnDate(today)).toList();
    final tomorrowHours = allHours.where((h) => h.isOnDate(tomorrow)).toList();
    final visibleHours = _hoursForScope(allHours, now);

    final safeSelectedIdx = visibleHours.isEmpty
        ? 0
        : _selectedIndex.clamp(0, visibleHours.length - 1);
    final selectedHour =
        visibleHours.isNotEmpty ? visibleHours[safeSelectedIdx] : null;

    final currentVisual = weather != null
        ? weatherVisualFor(weather.weatherCode, weather.isDay)
        : (icon: Icons.cloud_outlined, color: rx.textMuted);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: Icon(Icons.arrow_back_rounded, color: rx.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Weather forecast',
              style: AppTheme.headerStyle(fontSize: 19, color: rx.textPrimary),
            ),
            Text(
              weather?.city ?? home.city,
              style: TextStyle(fontSize: 12, color: rx.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh weather',
            icon: home.loadingWeather
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: rx.accent,
                    ),
                  )
                : Icon(Icons.refresh_rounded, color: rx.textPrimary),
            onPressed: home.loadingWeather
                ? null
                : () => ref.read(homeProvider.notifier).fetchWeather(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(homeProvider.notifier).fetchWeather(),
        color: rx.accent,
        backgroundColor: rx.surface,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            if (weather != null) ...[
              OneUiCard(
                radius: 26,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [rx.briefStart, rx.briefMid, rx.briefEnd],
                ),
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: rx.surface.withValues(
                            alpha: context.isDark ? 0.55 : 0.78),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(currentVisual.icon,
                          size: 28, color: currentVisual.color),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Now • ${weather.temperature.round()}°C',
                            style: AppTheme.headerStyle(
                              fontSize: 21,
                              color: rx.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${weather.condition} • ${weather.humidity}% humidity • ${weather.windSpeed.toStringAsFixed(1)} km/h',
                            style: TextStyle(
                              fontSize: 12,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 6),
                      decoration: BoxDecoration(
                        color: rx.surface.withValues(
                            alpha: context.isDark ? 0.65 : 0.85),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        weather.uvIndex != null
                            ? 'UV ${weather.uvIndex!.toStringAsFixed(1)}'
                            : 'UV --',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: uvColorFor(weather.uvIndex, rx: rx),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            // Capsule Scope Tabs
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: rx.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: rx.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _ScopeTabButton(
                      label: 'Now → Next',
                      selected: _scope == _ForecastScope.upcoming,
                      onTap: () => setState(() {
                        _scope = _ForecastScope.upcoming;
                        _selectedIndex = 0;
                      }),
                    ),
                  ),
                  Expanded(
                    child: _ScopeTabButton(
                      label: 'Today (${DateFormat('d/M').format(today)})',
                      selected: _scope == _ForecastScope.today,
                      onTap: () => setState(() {
                        _scope = _ForecastScope.today;
                        _selectedIndex = now.hour.clamp(0, 23);
                      }),
                    ),
                  ),
                  Expanded(
                    child: _ScopeTabButton(
                      label: 'Tomorrow (${DateFormat('d/M').format(tomorrow)})',
                      selected: _scope == _ForecastScope.tomorrow,
                      onTap: () => setState(() {
                        _scope = _ForecastScope.tomorrow;
                        _selectedIndex = 0;
                      }),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 12),

            if (visibleHours.isEmpty)
              OneUiCard(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Text(
                      home.loadingWeather
                          ? 'Fetching hourly forecast...'
                          : (home.weatherError ??
                              'Hourly forecast unavailable. Pull down to refresh.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: rx.textSecondary),
                    ),
                    if (!home.loadingWeather) ...[
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: () =>
                            ref.read(homeProvider.notifier).fetchWeather(),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Load Forecast'),
                      ),
                    ],
                  ],
                ),
              )
            else ...[
              OneUiCard(
                radius: 24,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
                      child: Row(
                        children: [
                          Text(
                            _scope == _ForecastScope.upcoming
                                ? '${visibleHours.length}-hour forecast'
                                : '${visibleHours.length}-hour forecast • ${DateFormat('EEE, MMM d').format(_scope == _ForecastScope.today ? today : tomorrow)}',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: rx.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Swipe →',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: rx.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: rx.border),
                    _HourlyCurveTimeline(
                      hours: visibleHours,
                      now: now,
                      selectedIndex: safeSelectedIdx,
                      onSelectHour: (i) => setState(() => _selectedIndex = i),
                    ),
                  ],
                ),
              ),

              if (selectedHour != null) ...[
                const SizedBox(height: 12),
                _SelectedHourDetailsCard(item: selectedHour, now: now),
              ],
            ],

            if (todayHours.isNotEmpty || tomorrowHours.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  if (todayHours.isNotEmpty)
                    Expanded(
                      child: _DayOutlookCard(
                        title: 'Today',
                        dateLabel: DateFormat('EEE, MMM d').format(today),
                        hours: todayHours,
                        selected: _scope == _ForecastScope.today,
                        onTap: () => setState(() {
                          _scope = _ForecastScope.today;
                          _selectedIndex =
                              now.hour.clamp(0, todayHours.length - 1);
                        }),
                      ),
                    ),
                  if (todayHours.isNotEmpty && tomorrowHours.isNotEmpty)
                    const SizedBox(width: 10),
                  if (tomorrowHours.isNotEmpty)
                    Expanded(
                      child: _DayOutlookCard(
                        title: 'Tomorrow',
                        dateLabel: DateFormat('EEE, MMM d').format(tomorrow),
                        hours: tomorrowHours,
                        selected: _scope == _ForecastScope.tomorrow,
                        onTap: () => setState(() {
                          _scope = _ForecastScope.tomorrow;
                          _selectedIndex = 0;
                        }),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScopeTabButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? rx.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? rx.onAccent : rx.textSecondary,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

class _HourlyCurveTimeline extends StatelessWidget {
  static const double _colWidth = 68.0;
  static const double _stripHeight = 208.0;
  static const double _curveTop = 44.0;
  static const double _curveHeight = 36.0;

  final List<HourlyForecastItem> hours;
  final DateTime now;
  final int selectedIndex;
  final ValueChanged<int> onSelectHour;

  const _HourlyCurveTimeline({
    required this.hours,
    required this.now,
    required this.selectedIndex,
    required this.onSelectHour,
  });

  double _minTemp() {
    var minT = hours.first.temperature;
    for (final h in hours) {
      if (h.temperature < minT) minT = h.temperature;
    }
    return minT;
  }

  double _maxTemp() {
    var maxT = hours.first.temperature;
    for (final h in hours) {
      if (h.temperature > maxT) maxT = h.temperature;
    }
    return maxT;
  }

  double _yForTemp(double temp, double minT, double maxT) {
    final span = math.max(4.0, maxT - minT);
    final mid = (minT + maxT) / 2.0;
    final norm = ((temp - (mid - span / 2.0)) / span).clamp(0.0, 1.0);
    return _curveTop + (1.0 - norm) * _curveHeight;
  }

  bool _isNowHour(HourlyForecastItem h) =>
      h.time.year == now.year &&
      h.time.month == now.month &&
      h.time.day == now.day &&
      h.time.hour == now.hour;

  String _headerForHour(HourlyForecastItem h) {
    if (_isNowHour(h)) return 'Now';
    if (h.time.hour == 0) return DateFormat('dd/MM').format(h.time);
    return h.hourLabel;
  }

  String _windLabel(double wind) {
    final text = wind >= 10
        ? wind.toStringAsFixed(0)
        : wind.toStringAsFixed(1);
    return '${text}km/h';
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final totalWidth = math.max(
      MediaQuery.of(context).size.width - 34,
      hours.length * _colWidth,
    );
    final minT = _minTemp();
    final maxT = _maxTemp();

    final points = <Offset>[
      for (var i = 0; i < hours.length; i++)
        Offset(
          (i + 0.5) * _colWidth,
          _yForTemp(hours[i].temperature, minT, maxT),
        ),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: SizedBox(
        width: totalWidth,
        height: _stripHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _TempCurvePainter(
                  points: points,
                  selectedIndex: selectedIndex,
                  colWidth: _colWidth,
                  gridColor: rx.border.withValues(alpha: 0.7),
                  curveColor: rx.warning,
                  dotColor: rx.accent,
                  dotBorderColor: rx.surface,
                ),
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < hours.length; i++)
                  _buildHourColumn(context, i, hours[i], points[i]),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHourColumn(
    BuildContext context,
    int index,
    HourlyForecastItem h,
    Offset node,
  ) {
    final rx = context.rx;
    final isSelected = index == selectedIndex;
    final isNow = _isNowHour(h);
    final isMidnight = h.time.hour == 0 && !isNow;
    final visual = weatherVisualFor(h.weatherCode, h.isDay);

    final topText = _headerForHour(h);
    final tempTop = node.dy + 10;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelectHour(index),
      child: Container(
        width: _colWidth,
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? rx.accent.withValues(alpha: 0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: Text(
                topText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: (isNow || isMidnight || isSelected)
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: isMidnight
                      ? rx.warning
                      : (isNow || isSelected
                          ? rx.accent
                          : rx.textSecondary),
                ),
              ),
            ),
            Positioned(
              top: tempTop - 4,
              left: 0,
              right: 0,
              child: Text(
                '${h.temperature.round()}°',
                textAlign: TextAlign.center,
                style: AppTheme.headerStyle(
                  fontSize: 16,
                  color: isSelected ? rx.textPrimary : rx.textSecondary,
                ),
              ),
            ),
            Positioned(
              top: 122,
              left: 0,
              right: 0,
              child: Icon(visual.icon, size: 22, color: visual.color),
            ),
            Positioned(
              top: 156,
              left: 2,
              right: 2,
              child: Text(
                _windLabel(h.windSpeed),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  color: rx.textSecondary,
                ),
                maxLines: 1,
              ),
            ),
            if (h.precipitationProbability > 0)
              Positioned(
                top: 175,
                left: 0,
                right: 0,
                child: Text(
                  '${h.precipitationProbability}% rain',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: h.precipitationProbability >= 35
                        ? rx.info
                        : rx.textMuted,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TempCurvePainter extends CustomPainter {
  final List<Offset> points;
  final int selectedIndex;
  final double colWidth;
  final Color gridColor;
  final Color curveColor;
  final Color dotColor;
  final Color dotBorderColor;

  const _TempCurvePainter({
    required this.points,
    required this.selectedIndex,
    required this.colWidth,
    required this.gridColor,
    required this.curveColor,
    required this.dotColor,
    required this.dotBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.7;
    for (var i = 1; i < points.length; i++) {
      final x = i * colWidth;
      canvas.drawLine(
        Offset(x, 36),
        Offset(x, size.height - 12),
        gridPaint,
      );
    }

    final curvePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final ctrlX = (p0.dx + p1.dx) / 2.0;
      curvePath.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(curvePath)
      ..lineTo(points.last.dx, 92)
      ..lineTo(points.first.dx, 92)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          curveColor.withValues(alpha: 0.2),
          curveColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 38, size.width, 60));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = curveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(curvePath, linePaint);

    if (selectedIndex >= 0 && selectedIndex < points.length) {
      final p = points[selectedIndex];
      canvas.drawCircle(
        p,
        6.5,
        Paint()..color = dotColor.withValues(alpha: 0.25),
      );
      canvas.drawCircle(p, 4.2, Paint()..color = dotColor);
      canvas.drawCircle(
        p,
        4.2,
        Paint()
          ..color = dotBorderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TempCurvePainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.points != points ||
        oldDelegate.gridColor != gridColor;
  }
}

class _SelectedHourDetailsCard extends StatelessWidget {
  final HourlyForecastItem item;
  final DateTime now;

  const _SelectedHourDetailsCard({required this.item, required this.now});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final isNow = item.time.year == now.year &&
        item.time.month == now.month &&
        item.time.day == now.day &&
        item.time.hour == now.hour;
    final dayLabel = DateFormat('EEE, MMM d').format(item.time);
    final visual = weatherVisualFor(item.weatherCode, item.isDay);

    return OneUiCard(
      radius: 22,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(visual.icon, size: 20, color: visual.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${isNow ? 'Now' : item.hourLabel} • $dayLabel • ${item.condition}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: rx.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${item.temperature.toStringAsFixed(1)}°C',
                  style: AppTheme.headerStyle(fontSize: 16, color: rx.accent),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: rx.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: _MiniMetric(
                    label: 'Rain',
                    value: '${item.precipitationProbability}%',
                    valueColor: item.precipitationProbability >= 35
                        ? rx.info
                        : rx.textPrimary,
                  ),
                ),
                Expanded(
                  child: _MiniMetric(
                    label: 'Humidity',
                    value: '${item.humidity}%',
                  ),
                ),
                Expanded(
                  child: _MiniMetric(
                    label: 'Wind',
                    value: '${item.windSpeed.toStringAsFixed(1)} km/h',
                  ),
                ),
                Expanded(
                  child: _MiniMetric(
                    label: 'UV',
                    value: item.uvIndex != null
                        ? item.uvIndex!.toStringAsFixed(1)
                        : '--',
                    valueColor: uvColorFor(item.uvIndex, rx: rx),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _MiniMetric({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: rx.textMuted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: valueColor ?? rx.textPrimary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _DayOutlookCard extends StatelessWidget {
  final String title;
  final String dateLabel;
  final List<HourlyForecastItem> hours;
  final bool selected;
  final VoidCallback onTap;

  const _DayOutlookCard({
    required this.title,
    required this.dateLabel,
    required this.hours,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    var minT = hours.first.temperature;
    var maxT = hours.first.temperature;
    var peakRain = 0;
    for (final h in hours) {
      if (h.temperature < minT) minT = h.temperature;
      if (h.temperature > maxT) maxT = h.temperature;
      if (h.precipitationProbability > peakRain) {
        peakRain = h.precipitationProbability;
      }
    }

    return OneUiCard(
      radius: 22,
      onTap: onTap,
      border: BorderSide(
        color: selected ? rx.accent : rx.border,
        width: selected ? 1.5 : 0.8,
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? rx.accent : rx.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                dateLabel,
                style: TextStyle(fontSize: 11, color: rx.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${maxT.round()}° / ${minT.round()}°',
            style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
          ),
          const SizedBox(height: 3),
          Text(
            'Peak rain $peakRain%',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: peakRain >= 35 ? rx.info : rx.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
