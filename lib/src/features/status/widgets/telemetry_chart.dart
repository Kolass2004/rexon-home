import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/status/models/status_models.dart';

enum TelemetryChartTab { all, cpu, memory }

class TelemetryChartCard extends StatefulWidget {
  final List<TelemetrySample> history;
  final double diskPercent;

  const TelemetryChartCard({
    super.key,
    required this.history,
    required this.diskPercent,
  });

  @override
  State<TelemetryChartCard> createState() => _TelemetryChartCardState();
}

class _TelemetryChartCardState extends State<TelemetryChartCard> {
  TelemetryChartTab _tab = TelemetryChartTab.all;
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    if (widget.history.isEmpty) return const SizedBox.shrink();

    final rx = context.rx;
    final idx =
        (_selectedIndex != null && _selectedIndex! < widget.history.length)
            ? _selectedIndex!
            : widget.history.length - 1;
    final activePoint = widget.history[idx];

    return OneUiCard(
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Live telemetry',
                  style: AppTheme.headerStyle(
                    fontSize: 16,
                    color: rx.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: rx.card,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final opt in const [
                      (tab: TelemetryChartTab.all, label: 'All'),
                      (tab: TelemetryChartTab.cpu, label: 'CPU'),
                      (tab: TelemetryChartTab.memory, label: 'RAM'),
                    ])
                      GestureDetector(
                        onTap: () => setState(() => _tab = opt.tab),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _tab == opt.tab
                                ? rx.accent
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: _tab == opt.tab
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _tab == opt.tab
                                  ? rx.onAccent
                                  : rx.textSecondary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (_tab != TelemetryChartTab.memory) ...[
                _LegendDot(
                  color: rx.accent,
                  label: 'CPU',
                  value: '${activePoint.cpu.toStringAsFixed(1)}%',
                ),
                const SizedBox(width: 14),
              ],
              if (_tab != TelemetryChartTab.cpu) ...[
                _LegendDot(
                  color: rx.success,
                  label: 'RAM',
                  value: '${activePoint.ram.toStringAsFixed(1)}%',
                ),
              ],
              const Spacer(),
              Text(
                DateFormat('HH:mm:ss').format(activePoint.timestamp),
                style: TextStyle(fontSize: 11.5, color: rx.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 134,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onTapDown: (d) =>
                      _selectAt(d.localPosition.dx, constraints.maxWidth),
                  onHorizontalDragUpdate: (d) =>
                      _selectAt(d.localPosition.dx, constraints.maxWidth),
                  onHorizontalDragEnd: (_) =>
                      setState(() => _selectedIndex = null),
                  child: CustomPaint(
                    painter: _TelemetryPainter(
                      samples: widget.history,
                      tab: _tab,
                      selectedIndex: _selectedIndex,
                      cpuColor: rx.accent,
                      ramColor: rx.success,
                      gridColor: rx.border,
                      labelColor: rx.textMuted,
                      guideColor: rx.textSecondary.withValues(alpha: 0.45),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _selectAt(double localX, double width) {
    if (widget.history.length < 2 || width <= 0) return;
    const padLeft = 30.0;
    const padRight = 6.0;
    final plotWidth = math.max(1.0, width - padLeft - padRight);
    final ratio = ((localX - padLeft) / plotWidth).clamp(0.0, 1.0);
    final idx = (ratio * (widget.history.length - 1)).round();
    setState(() => _selectedIndex = idx);
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  final String value;

  const _LegendDot({
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          '$label $value',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: rx.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _TelemetryPainter extends CustomPainter {
  final List<TelemetrySample> samples;
  final TelemetryChartTab tab;
  final int? selectedIndex;
  final Color cpuColor;
  final Color ramColor;
  final Color gridColor;
  final Color labelColor;
  final Color guideColor;

  _TelemetryPainter({
    required this.samples,
    required this.tab,
    this.selectedIndex,
    required this.cpuColor,
    required this.ramColor,
    required this.gridColor,
    required this.labelColor,
    required this.guideColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padLeft = 30.0;
    const padRight = 6.0;
    const padTop = 8.0;
    const padBottom = 16.0;

    final plotWidth = math.max(1.0, size.width - padLeft - padRight);
    final plotHeight = math.max(1.0, size.height - padTop - padBottom);

    double xFor(int i) =>
        padLeft + (i / math.max(samples.length - 1, 1)) * plotWidth;
    double yFor(double val) =>
        padTop + plotHeight - (val.clamp(0.0, 100.0) / 100.0) * plotHeight;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    for (final step in [0, 50, 100]) {
      final y = yFor(step.toDouble());
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        gridPaint,
      );
      textPainter.text = TextSpan(
        text: '$step',
        style: TextStyle(
          fontFamily: AppTheme.bodyFont,
          color: labelColor,
          fontSize: 10,
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(0, y - textPainter.height / 2));
    }

    if (tab != TelemetryChartTab.memory) {
      _drawSeries(
        canvas: canvas,
        color: cpuColor,
        values: samples.map((s) => s.cpu).toList(),
        xFor: xFor,
        yFor: yFor,
        plotBottom: padTop + plotHeight,
      );
    }

    if (tab != TelemetryChartTab.cpu) {
      _drawSeries(
        canvas: canvas,
        color: ramColor,
        values: samples.map((s) => s.ram).toList(),
        xFor: xFor,
        yFor: yFor,
        plotBottom: padTop + plotHeight,
      );
    }

    if (selectedIndex != null && selectedIndex! < samples.length) {
      final sx = xFor(selectedIndex!);
      final guidePaint = Paint()
        ..color = guideColor
        ..strokeWidth = 1.2;
      canvas.drawLine(
        Offset(sx, padTop),
        Offset(sx, padTop + plotHeight),
        guidePaint,
      );
    }

    if (samples.isNotEmpty) {
      final firstLabel = DateFormat('HH:mm').format(samples.first.timestamp);
      final lastLabel = DateFormat('HH:mm').format(samples.last.timestamp);

      textPainter.text = TextSpan(
        text: firstLabel,
        style: TextStyle(
          fontFamily: AppTheme.bodyFont,
          color: labelColor,
          fontSize: 10,
        ),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(padLeft, size.height - 13));

      textPainter.text = TextSpan(
        text: lastLabel,
        style: TextStyle(
          fontFamily: AppTheme.bodyFont,
          color: labelColor,
          fontSize: 10,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(size.width - padRight - textPainter.width, size.height - 13),
      );
    }
  }

  void _drawSeries({
    required Canvas canvas,
    required Color color,
    required List<double> values,
    required double Function(int) xFor,
    required double Function(double) yFor,
    required double plotBottom,
  }) {
    if (values.isEmpty) return;

    final path = Path();
    final area = Path();
    final pts = [
      for (var i = 0; i < values.length; i++) Offset(xFor(i), yFor(values[i]))
    ];

    path.moveTo(pts.first.dx, pts.first.dy);
    area.moveTo(pts.first.dx, plotBottom);
    area.lineTo(pts.first.dx, pts.first.dy);

    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final cpX = (p0.dx + p1.dx) / 2;
      path.cubicTo(cpX, p0.dy, cpX, p1.dy, p1.dx, p1.dy);
      area.cubicTo(cpX, p0.dy, cpX, p1.dy, p1.dx, p1.dy);
    }
    area.lineTo(pts.last.dx, plotBottom);
    area.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromLTRB(0, 0, pts.last.dx, plotBottom));
    canvas.drawPath(area, fillPaint);

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _TelemetryPainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.tab != tab ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.cpuColor != cpuColor ||
        oldDelegate.gridColor != gridColor;
  }
}
