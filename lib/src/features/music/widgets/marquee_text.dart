import 'dart:async';
import 'package:material_ui/material_ui.dart';

/// Smooth continuous horizontal marquee ticker (BitChord / Apple Music style)
/// that scrolls only when [text] exceeds available width, with a soft edge fade.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final TextAlign align;
  final double gap;
  final double pixelsPerSecond;
  final Duration pauseDuration;

  const MarqueeText(
    this.text, {
    super.key,
    this.style,
    this.align = TextAlign.start,
    this.gap = 42,
    this.pixelsPerSecond = 34,
    this.pauseDuration = const Duration(milliseconds: 1400),
  });

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _textWidth = 0;
  double _maxWidth = 0;
  bool _needsMeasure = true;
  Timer? _pauseTimer;

  bool get _shouldScroll => _textWidth > _maxWidth - 0.5 && _maxWidth > 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          _controller.value = 0;
          _scheduleScroll();
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _needsMeasure = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndStart());
  }

  @override
  void didUpdateWidget(covariant MarqueeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.gap != widget.gap ||
        oldWidget.pixelsPerSecond != widget.pixelsPerSecond) {
      _pauseTimer?.cancel();
      _controller.stop();
      _controller.value = 0;
      _needsMeasure = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndStart());
    }
  }

  @override
  void dispose() {
    _pauseTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _measureAndStart() {
    if (!mounted) return;
    _needsMeasure = false;
    final inherited = DefaultTextStyle.of(context).style;
    final style = widget.style != null ? inherited.merge(widget.style) : inherited;
    final tp = TextPainter(
      text: TextSpan(text: widget.text, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final newWidth = tp.width;
    final wasScrolling = _shouldScroll;
    final widthChanged = (newWidth - _textWidth).abs() > 0.5;
    _textWidth = newWidth;
    if (_shouldScroll) {
      final totalDist = _textWidth + widget.gap;
      final ms = ((totalDist / widget.pixelsPerSecond) * 1000)
          .round()
          .clamp(1200, 60000);
      _controller.duration = Duration(milliseconds: ms);
      _scheduleScroll();
    } else {
      _pauseTimer?.cancel();
      _controller.stop();
      _controller.value = 0;
    }
    if (wasScrolling != _shouldScroll || (_shouldScroll && widthChanged)) {
      setState(() {});
    }
  }

  void _scheduleScroll() {
    _pauseTimer?.cancel();
    if (!_shouldScroll) return;
    _pauseTimer = Timer(widget.pauseDuration, () {
      if (mounted && _shouldScroll) {
        _controller.forward(from: 0);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inherited = DefaultTextStyle.of(context).style;
    final style = widget.style != null ? inherited.merge(widget.style) : inherited;
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(ctx).width;
        if ((available - _maxWidth).abs() > 1.0 || _needsMeasure) {
          _maxWidth = available;
          _needsMeasure = false;
          WidgetsBinding.instance.addPostFrameCallback((_) => _measureAndStart());
        }

        if (!_shouldScroll) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: widget.align,
            style: style,
          );
        }

        final totalDist = _textWidth + widget.gap;
        return AnimatedBuilder(
          animation: _controller,
          builder: (_, child) {
            final dx = -_controller.value * totalDist;
            final leftStop = _controller.value > 0.002 ? 0.04 : 0.0;
            return ShaderMask(
              shaderCallback: (rect) => LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: const [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, leftStop, 0.92, 1.0],
              ).createShader(rect),
              blendMode: BlendMode.dstIn,
              child: ClipRect(
                child: SizedBox(
                  width: available,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    child: Transform.translate(
                      offset: Offset(dx, 0),
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.text, maxLines: 1, softWrap: false, style: style),
              SizedBox(width: widget.gap),
              Text(widget.text, maxLines: 1, softWrap: false, style: style),
            ],
          ),
        );
      },
    );
  }
}

