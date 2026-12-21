import 'package:material_ui/material_ui.dart';

/// BitChord-style Play/Pause button with pinch-dip spring choreography & press feedback.
class BitchordPlayPauseButton extends StatefulWidget {
  final bool isPlaying;
  final bool isBuffering;
  final VoidCallback onPressed;
  final double size;
  final double iconSize;
  final Color? backgroundColor;
  final Color iconColor;
  final bool circularFill;

  const BitchordPlayPauseButton({
    super.key,
    required this.isPlaying,
    required this.isBuffering,
    required this.onPressed,
    this.size = 72,
    this.iconSize = 38,
    this.backgroundColor,
    required this.iconColor,
    this.circularFill = true,
  });

  @override
  State<BitchordPlayPauseButton> createState() => _BitchordPlayPauseButtonState();
}

class _BitchordPlayPauseButtonState extends State<BitchordPlayPauseButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pinch;
  late final Animation<double> _scaleAnim;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _pinch = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.72)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.72, end: 1.06)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.06, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 25,
      ),
    ]).animate(_pinch);
  }

  @override
  void didUpdateWidget(covariant BitchordPlayPauseButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _pinch.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pinch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.isBuffering
        ? SizedBox(
            width: widget.iconSize * 0.68,
            height: widget.iconSize * 0.68,
            child: CircularProgressIndicator(
              strokeWidth: 2.8,
              color: widget.iconColor,
            ),
          )
        : AnimatedBuilder(
            animation: _scaleAnim,
            builder: (_, iconChild) => Transform.scale(
              scale: _scaleAnim.value,
              child: iconChild,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (c, anim) => ScaleTransition(
                scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
                child: FadeTransition(opacity: anim, child: c),
              ),
              child: Icon(
                widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                key: ValueKey(widget.isPlaying),
                size: widget.iconSize,
                color: widget.iconColor,
              ),
            ),
          );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        _pinch.forward(from: 0);
        widget.onPressed();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.90 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: widget.circularFill
            ? AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                width: widget.size,
                height: widget.size,
                decoration: BoxDecoration(
                  color: widget.backgroundColor ?? Colors.white,
                  borderRadius:
                      BorderRadius.circular(widget.isPlaying ? widget.size * 0.36 : widget.size / 2),
                  boxShadow: widget.backgroundColor == null
                      ? null
                      : [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                child: Center(child: child),
              )
            : SizedBox(
                width: widget.size,
                height: widget.size,
                child: Center(child: child),
              ),
      ),
    );
  }
}

/// BitChord-style conveyor skip button with directional slide impulse & halo flash.
class BitchordSkipButton extends StatefulWidget {
  final bool isNext;
  final VoidCallback onPressed;
  final Color color;
  final double iconSize;

  const BitchordSkipButton({
    super.key,
    required this.isNext,
    required this.onPressed,
    required this.color,
    this.iconSize = 36,
  });

  @override
  State<BitchordSkipButton> createState() => _BitchordSkipButtonState();
}

class _BitchordSkipButtonState extends State<BitchordSkipButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _impulse;
  late final Animation<double> _slide;
  late final Animation<double> _halo;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _impulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _slide = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 38,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 62,
      ),
    ]).animate(_impulse);
    _halo = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 70),
    ]).animate(_impulse);
  }

  @override
  void dispose() {
    _impulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dir = widget.isNext ? 1.0 : -1.0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: () {
        _impulse.forward(from: 0);
        widget.onPressed();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.88 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: SizedBox(
          width: widget.iconSize + 18,
          height: widget.iconSize + 18,
          child: AnimatedBuilder(
            animation: _impulse,
            builder: (_, icon) => Stack(
              alignment: Alignment.center,
              children: [
                if (_halo.value > 0.01)
                  Container(
                    width: (widget.iconSize + 16) * (0.78 + 0.28 * _halo.value),
                    height: (widget.iconSize + 16) * (0.78 + 0.28 * _halo.value),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color.withValues(alpha: 0.14 * _halo.value),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(dir * 7.5 * _slide.value, 0),
                  child: icon,
                ),
              ],
            ),
            child: Icon(
              widget.isNext ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
              size: widget.iconSize,
              color: widget.color,
            ),
          ),
        ),
      ),
    );
  }
}

