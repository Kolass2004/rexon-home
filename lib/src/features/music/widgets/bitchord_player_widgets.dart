import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/features/music/models/music_models.dart';

/// Exact SVG vector assets & motion controls ported from BitChord:
/// `ic_lossless.xml`, `ic_player_play.xml`, `ic_player_pause.xml`,
/// `ic_player_next.xml`, `ic_player_previous.xml`, and `BitChordIcons.kt`.
class BitChordVectors {
  static String losslessSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 53.36">
  <path fill="$hexColor" d="M34.91,0.02C39.25,-0.25 43.39,2.87 46.18,5.88C54.99,15.38 61.48,37.82 69.92,45.87C76.7,52.34 86.26,50.71 91.61,43.09C94.75,38.61 95.38,34.43 96.44,29.32L96.65,28.76C97.12,28.25 99.13,28.26 99.64,28.76C100.38,29.48 99.64,34.39 99.38,35.61C97.69,43.62 92.22,50.85 83.99,52.87C72.52,55.68 62.66,46.96 57.54,37.45C52.66,28.39 48.03,14.95 40.38,7.71C36.68,4.21 31.66,3.26 27.6,6.73C21.53,11.91 20.47,20.99 20.23,28.5C20.23,29.66 20.73,33.76 20.03,34.51C19.62,34.96 17.59,35.02 17.07,34.62C15.94,33.75 17.02,22.58 17.52,20.36C19.24,12.71 23.09,4.35 30.65,1.11C32.02,0.52 33.43,0.12 34.91,0.02Z"/>
  <path fill="$hexColor" d="M62.45,0.01C67.1,-0.25 71.13,2.56 74.24,5.74C78.83,10.42 82.01,18.23 82.8,24.68C83.14,27.49 83.39,30.58 83.37,33.4C83.36,34.47 83.09,34.77 81.94,34.81C81.09,34.84 79.96,34.83 79.77,33.79C79.48,30.89 79.7,27.85 79.29,24.91C78.18,17.01 73.17,5.23 63.77,4.91C57.58,4.7 52.71,12.56 50.8,17.64C50.59,18.21 50.25,18.42 49.68,18.29C49.28,18.2 46.84,15.72 47.06,15.23C47.7,13.84 48.27,12.22 49.02,10.85C51.67,6 56.51,0.34 62.45,0.01Z"/>
  <path fill="$hexColor" d="M18.17,22.97C18.51,22.93 18.67,23.16 18.74,23.47C19.3,26.07 17.6,31.34 16.43,33.73C14.87,36.88 12.16,39.72 8.71,40.76C5.61,41.69 1.66,41.15 0.25,37.75C-0.59,35.72 0.87,33.19 3.09,34.16C4.02,34.57 4.21,36.12 5.42,36.32C7.31,36.64 9.57,34.48 10.67,33.14C12.84,30.49 14.37,26.47 16.82,24.06C17.16,23.73 17.7,23.02 18.17,22.97Z"/>
  <path fill="$hexColor" d="M51.14,34.97C51.51,34.92 53.68,38.11 53.78,38.61C53.91,39.25 53.03,40.3 52.66,40.92C45.32,53.26 30.2,57.88 19.65,46.63C17.8,44.66 15.86,41.48 15.46,38.79C15.32,37.88 18.55,36.42 19.24,36.49C19.47,36.52 19.62,36.7 19.69,36.91C21.52,41.3 25.09,46.53 29.74,48.36C36.87,51.17 44.19,46.1 47.76,40.02C48.27,39.15 49.68,35.14 51.14,34.97Z"/>
</svg>''';

  static String playSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 960">
  <path fill="$hexColor" d="M406.6,242.0 L699.6,433.1 A56,56 0 0 1 699.6,526.9 L406.6,718.0 A56,56 0 0 1 320.0,671.0 L320.0,289.0 A56,56 0 0 1 406.6,242.0 Z"/>
</svg>''';

  static String pauseSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 960">
  <path fill="$hexColor" d="M325,240 L405,240 A40,40 0 0 1 445,280 L445,680 A40,40 0 0 1 405,720 L325,720 A40,40 0 0 1 285,680 L285,280 A40,40 0 0 1 325,240 Z M555,240 L635,240 A40,40 0 0 1 675,280 L675,680 A40,40 0 0 1 635,720 L555,720 A40,40 0 0 1 515,680 L515,280 A40,40 0 0 1 555,240 Z"/>
</svg>''';

  static String nextSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 960">
  <path fill="$hexColor" d="M144.5,207.9 L462.0,434.4 A56,56 0 0 1 462.0,525.6 L144.5,752.1 A56,56 0 0 1 55.9,706.5 L55.9,253.5 A56,56 0 0 1 144.5,207.9 Z M563.7,207.9 L881.3,434.4 A56,56 0 0 1 881.3,525.6 L563.7,752.1 A56,56 0 0 1 475.2,706.5 L475.2,253.5 A56,56 0 0 1 563.7,207.9 Z"/>
</svg>''';

  static String previousSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 960">
  <path fill="$hexColor" d="M814.2,207.9 L496.7,434.4 A56,56 0 0 0 496.7,525.6 L814.2,752.1 A56,56 0 0 0 902.7,706.5 L902.7,253.5 A56,56 0 0 0 814.2,207.9 Z M398.3,207.9 L80.7,434.4 A56,56 0 0 0 80.7,525.6 L398.3,752.1 A56,56 0 0 0 486.8,706.5 L486.8,253.5 A56,56 0 0 0 398.3,207.9 Z"/>
</svg>''';

  static String starSvg(String hexColor, {required bool filled}) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M12,3.86 L14.33,9.66 L20.56,10.08 L15.77,14.08 L17.29,20.14 L12,16.82 L6.71,20.14 L8.23,14.08 L3.44,10.08 L9.67,9.66 Z"
        stroke="$hexColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"
        fill="${filled ? hexColor : 'none'}"/>
</svg>''';

  static String lyricsQuoteSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path d="M6,3.5 L18,3.5 Q21,3.5 21,6.5 L21,15 Q21,18 18,18 L10,18 L6,21 L6,18 Q3,18 3,15 L3,6.5 Q3,3.5 6,3.5 Z"
        fill="none" stroke="$hexColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>
  <path fill="$hexColor" d="M7.6,8 L10.6,8 L10.6,11.1 Q10.6,13.2 8.1,13.7 L8.1,12.3 Q9.3,12 9.3,11 L7.6,11 Z"/>
  <path fill="$hexColor" d="M12.8,8 L15.8,8 L15.8,11.1 Q15.8,13.2 13.3,13.7 L13.3,12.3 Q14.5,12 14.5,11 L12.8,11 Z"/>
</svg>''';

  static String airPlaySvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="-0.8 -0.8 27.6 27.2">
  <path fill="$hexColor" stroke="$hexColor" stroke-width="0.6" stroke-linejoin="round" d="M0 12.8125C0 16.5137 1.5918 19.8535 4.12109 22.1777C4.25781 22.3145 4.41406 22.3047 4.53125 22.168L5.04883 21.6016C5.16602 21.4453 5.15625 21.3086 5.01953 21.1816C2.77344 19.0918 1.33789 16.1035 1.33789 12.8125C1.33789 6.55273 6.52344 1.35742 12.8027 1.35742C19.0918 1.35742 24.2676 6.55273 24.2676 12.8125C24.2676 16.1133 22.8223 19.1113 20.5664 21.1914C20.4297 21.3281 20.4199 21.4648 20.5371 21.6113L21.0547 22.1875C21.1719 22.3242 21.3281 22.334 21.4551 22.1973C24.0039 19.873 25.6055 16.5234 25.6055 12.8125C25.6055 5.79102 19.873 0 12.8027 0C5.74219 0 0 5.79102 0 12.8125Z"/>
  <path fill="$hexColor" stroke="$hexColor" stroke-width="0.6" stroke-linejoin="round" d="M3.67188 12.8125C3.67188 15.4199 4.77539 17.7637 6.5625 19.4238C6.69922 19.5605 6.85547 19.541 6.97266 19.4043L7.48047 18.8574C7.61719 18.7207 7.59766 18.5645 7.4707 18.418C5.9668 17.0215 5.01953 15.0195 5.01953 12.8125C5.01953 8.55469 8.53516 5.0293 12.8027 5.0293C17.0801 5.0293 20.5859 8.55469 20.5859 12.8125C20.5859 15.0293 19.6387 17.041 18.125 18.4277C17.998 18.5742 17.9785 18.7305 18.1055 18.8672L18.623 19.4336C18.7402 19.5703 18.8965 19.5801 19.0332 19.4434C20.8203 17.7832 21.9434 15.4297 21.9434 12.8125C21.9434 7.80273 17.8418 3.67188 12.8027 3.67188C7.76367 3.67188 3.67188 7.80273 3.67188 12.8125Z"/>
  <path fill="$hexColor" stroke="$hexColor" stroke-width="0.6" stroke-linejoin="round" d="M7.33398 12.8125C7.33398 14.3164 7.97852 15.6836 8.99414 16.6406C9.12109 16.7773 9.27734 16.7773 9.4043 16.6309L9.92188 16.0938C10.0586 15.9473 10.0488 15.8008 9.93164 15.6543C9.16992 14.9512 8.69141 13.9258 8.69141 12.8125C8.69141 10.5664 10.5566 8.69141 12.8027 8.69141C15.0488 8.69141 16.9238 10.5664 16.9238 12.8125C16.9238 13.9355 16.4355 14.9707 15.6543 15.6738C15.5371 15.8203 15.5273 15.9668 15.6641 16.1133L16.1914 16.6602C16.3184 16.7969 16.4648 16.7969 16.5918 16.6602C17.627 15.7031 18.2715 14.3262 18.2715 12.8125C18.2715 9.81445 15.8203 7.34375 12.8027 7.34375C9.79492 7.34375 7.33398 9.81445 7.33398 12.8125Z"/>
  <path fill="$hexColor" stroke="$hexColor" stroke-width="1.6" stroke-linejoin="round" d="M5.07812 25.2148L20.4883 25.2148C21.0059 25.2148 21.2012 24.668 20.8789 24.2969L13.2715 15.6934C13.0176 15.4004 12.5586 15.4004 12.3047 15.6934L4.69727 24.2969C4.36523 24.6777 4.57031 25.2148 5.07812 25.2148Z"/>
</svg>''';

  static String autoMixSvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path fill="none" stroke="$hexColor" stroke-width="2" stroke-linecap="round" d="M11.7,16.5 A5.65,5.65 0 1,1 11.7,7.5"/>
  <path fill="$hexColor" fill-rule="evenodd" d="M9.4,12 A5.8,5.8 0 0,1 21,12 A5.8,5.8 0 0,1 9.4,12 Z M13.8,12 A1.4,1.4 0 0,1 16.6,12 A1.4,1.4 0 0,1 13.8,12 Z"/>
</svg>''';

  static String infinitySvg(String hexColor) => '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
  <path fill="none" stroke="$hexColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"
        d="M12,12 C10.1,9.1 8.7,8 7.1,8 A4,4 0 0,0 7.1,16 C8.7,16 10.1,14.9 12,12 C13.9,9.1 15.3,8 16.9,8 A4,4 0 0,1 16.9,16 C15.3,16 13.9,14.9 12,12"/>
</svg>''';

  static String colorHex(Color c) {
    final argb = c.toARGB32();
    final r = ((argb >> 16) & 0xFF).toRadixString(16).padLeft(2, '0');
    final g = ((argb >> 8) & 0xFF).toRadixString(16).padLeft(2, '0');
    final b = (argb & 0xFF).toRadixString(16).padLeft(2, '0');
    return '#$r$g$b';
  }
}

class BitChordSvgIcon extends StatelessWidget {
  final String svg;
  final double width;
  final double height;
  final double opacity;

  const BitChordSvgIcon({
    super.key,
    required this.svg,
    required this.width,
    required this.height,
    this.opacity = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final widget = SvgPicture.string(
      svg,
      width: width,
      height: height,
    );
    if (opacity >= 0.999) return widget;
    return Opacity(opacity: opacity, child: widget);
  }
}

/// Exact BitChord rounded Play/Pause icon (no background circle) with pinch-bounce physics.
class BitChordPlayPauseGlyph extends StatefulWidget {
  final bool isPlaying;
  final bool isBuffering;
  final VoidCallback onPressed;
  final double iconSize;
  final double touchSize;
  final Color color;

  const BitChordPlayPauseGlyph({
    super.key,
    required this.isPlaying,
    required this.isBuffering,
    required this.onPressed,
    this.iconSize = 68,
    this.touchSize = 86,
    this.color = Colors.white,
  });

  @override
  State<BitChordPlayPauseGlyph> createState() => _BitChordPlayPauseGlyphState();
}

class _BitChordPlayPauseGlyphState extends State<BitChordPlayPauseGlyph>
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
        tween: Tween(begin: 1.0, end: 0.74).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 0.74, end: 1.06).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.06, end: 1.0).chain(CurveTween(curve: Curves.easeOut)),
        weight: 25,
      ),
    ]).animate(_pinch);
  }

  @override
  void didUpdateWidget(covariant BitChordPlayPauseGlyph oldWidget) {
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
    final hex = BitChordVectors.colorHex(widget.color);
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
        scale: _pressed ? 0.88 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: widget.touchSize,
          height: widget.touchSize,
          child: Center(
            child: widget.isBuffering
                ? SizedBox(
                    width: widget.iconSize * 0.45,
                    height: widget.iconSize * 0.45,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      color: widget.color,
                    ),
                  )
                : AnimatedBuilder(
                    animation: _scaleAnim,
                    builder: (_, child) => Transform.scale(
                      scale: _scaleAnim.value,
                      child: child,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      transitionBuilder: (c, anim) => ScaleTransition(
                        scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
                        child: FadeTransition(opacity: anim, child: c),
                      ),
                      child: Opacity(
                        key: ValueKey(widget.isPlaying),
                        opacity: widget.color.a,
                        child: SvgPicture.string(
                          widget.isPlaying
                              ? BitChordVectors.pauseSvg(hex)
                              : BitChordVectors.playSvg(hex),
                          width: widget.iconSize,
                          height: widget.iconSize,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Exact BitChord rounded double-triangle Skip button with conveyor slide + pinch.
class BitChordSkipGlyph extends StatefulWidget {
  final bool isNext;
  final VoidCallback onPressed;
  final double width;
  final double height;
  final double touchWidth;
  final double touchHeight;
  final Color color;

  const BitChordSkipGlyph({
    super.key,
    required this.isNext,
    required this.onPressed,
    this.width = 52,
    this.height = 44,
    this.touchWidth = 68,
    this.touchHeight = 58,
    this.color = Colors.white,
  });

  @override
  State<BitChordSkipGlyph> createState() => _BitChordSkipGlyphState();
}

class _BitChordSkipGlyphState extends State<BitChordSkipGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _impulse;
  late final Animation<double> _slide;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _impulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _slide = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 38,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 62,
      ),
    ]).animate(_impulse);
  }

  @override
  void dispose() {
    _impulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hex = BitChordVectors.colorHex(widget.color);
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
        scale: _pressed ? 0.86 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: SizedBox(
          width: widget.touchWidth,
          height: widget.touchHeight,
          child: Center(
            child: AnimatedBuilder(
              animation: _slide,
              builder: (_, child) => Transform.translate(
                offset: Offset(dir * 7.0 * _slide.value, 0),
                child: child,
              ),
              child: Transform.scale(
                scaleX: 1.0,
                scaleY: 0.85,
                child: Opacity(
                  opacity: widget.color.a,
                  child: SvgPicture.string(
                    widget.isNext
                        ? BitChordVectors.nextSvg(hex)
                        : BitChordVectors.previousSvg(hex),
                    width: widget.width,
                    height: widget.height,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// BitChord's `ThinSlider`: no circular thumb, smooth height growth when dragged.
class BitChordThinSlider extends StatefulWidget {
  final double value; // 0..1
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final double idleHeight;
  final double activeHeight;
  final double activeAlpha;
  final double inactiveAlpha;

  const BitChordThinSlider({
    super.key,
    required this.value,
    this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.idleHeight = 4.5,
    this.activeHeight = 8.5,
    this.activeAlpha = 0.84,
    this.inactiveAlpha = 0.22,
  });

  @override
  State<BitChordThinSlider> createState() => _BitChordThinSliderState();
}

class _BitChordThinSliderState extends State<BitChordThinSlider> {
  bool _dragging = false;
  double? _localValue;

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    final next = (dx / width).clamp(0.0, 1.0);
    setState(() => _localValue = next);
    widget.onChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final effective = (_dragging ? _localValue : widget.value)?.clamp(0.0, 1.0) ?? 0.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) {
            setState(() => _dragging = true);
            final val = (d.localPosition.dx / w).clamp(0.0, 1.0);
            _localValue = val;
            widget.onChangeStart?.call(val);
            widget.onChanged?.call(val);
          },
          onHorizontalDragUpdate: (d) => _updateFromDx(d.localPosition.dx, w),
          onHorizontalDragEnd: (_) {
            final finalVal = _localValue ?? widget.value;
            setState(() => _dragging = false);
            widget.onChangeEnd?.call(finalVal.clamp(0.0, 1.0));
          },
          onTapDown: (d) {
            final val = (d.localPosition.dx / w).clamp(0.0, 1.0);
            widget.onChanged?.call(val);
            widget.onChangeEnd?.call(val);
          },
          child: SizedBox(
            height: 24,
            width: double.infinity,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                height: _dragging ? widget.activeHeight : widget.idleHeight,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: widget.inactiveAlpha),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: effective,
                    heightFactor: 1.0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(
                          alpha: _dragging ? 0.96 : widget.activeAlpha,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// BitChord's `PlaybackQualityLabel` shown centered below the scrubber.
class BitChordQualityBadge extends StatefulWidget {
  final StreamResolutionInfo? streamInfo;
  final bool loadingLossless;
  final VoidCallback? onTap;

  const BitChordQualityBadge({
    super.key,
    required this.streamInfo,
    this.loadingLossless = false,
    this.onTap,
  });

  @override
  State<BitChordQualityBadge> createState() => _BitChordQualityBadgeState();
}

class _BitChordQualityBadgeState extends State<BitChordQualityBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.loadingLossless) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant BitChordQualityBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loadingLossless != oldWidget.loadingLossless) {
      if (widget.loadingLossless) {
        _pulse.repeat(reverse: true);
      } else {
        _pulse.stop();
      }
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.streamInfo;
    final tint = Colors.white.withValues(alpha: 0.72);
    final hex = BitChordVectors.colorHex(Colors.white);

    if (widget.loadingLossless && (info == null || !info.isLossless)) {
      return FadeTransition(
        opacity: Tween<double>(begin: 0.35, end: 0.85).animate(_pulse),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BitChordSvgIcon(
              svg: BitChordVectors.losslessSvg(hex),
              width: 15,
              height: 8,
              opacity: 0.85,
            ),
            const SizedBox(width: 5),
            Text(
              'Loading lossless...',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tint,
              ),
            ),
          ],
        ),
      );
    }

    if (info == null) return const SizedBox(height: 16);

    final isLossless = info.isLossless;
    final text = info.qualityBadgeText;

    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isLossless)
            BitChordSvgIcon(
              svg: BitChordVectors.losslessSvg(hex),
              width: 15,
              height: 8,
              opacity: 0.78,
            )
          else
            Icon(
              Icons.headphones_rounded,
              size: 13,
              color: tint,
            ),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tint,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Applies BitChord's smooth cubic `artworkBottomFade` so full-bleed top art melts into the ambient surface.
class BitChordArtworkFade extends StatelessWidget {
  final Widget child;
  final double fadeFraction;

  const BitChordArtworkFade({
    super.key,
    required this.child,
    this.fadeFraction = 0.28,
  });

  @override
  Widget build(BuildContext context) {
    final start = (1.0 - fadeFraction).clamp(0.45, 0.95);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: [0.0, start, start + fadeFraction * 0.45, 1.0],
        colors: const [
          Colors.black,
          Colors.black,
          Color(0x99000000),
          Colors.transparent,
        ],
      ).createShader(bounds),
      child: child,
    );
  }
}

/// Queue icon with corner Repeat/Shuffle and Bottom-Right AutoPlay ∞ indicators matching Screenshots 2 & 3.
class BitChordQueueStatusIcon extends StatelessWidget {
  final Color color;
  final bool shuffleEnabled;
  final MusicRepeatMode repeatMode;
  final bool autoplayEnabled;

  const BitChordQueueStatusIcon({
    super.key,
    required this.color,
    required this.shuffleEnabled,
    required this.repeatMode,
    required this.autoplayEnabled,
  });

  @override
  Widget build(BuildContext context) {
    final hex = BitChordVectors.colorHex(color);
    return SizedBox(
      width: 28,
      height: 26,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Icon(Icons.format_list_bulleted_rounded, size: 25, color: color),
          if (repeatMode != MusicRepeatMode.off)
            Positioned(
              right: 0,
              top: 0,
              child: Icon(
                repeatMode == MusicRepeatMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                size: 11,
                color: color,
              ),
            )
          else if (shuffleEnabled)
            Positioned(
              right: 0,
              top: 0,
              child: Icon(Icons.shuffle_rounded, size: 11, color: color),
            ),
          if (autoplayEnabled)
            Positioned(
              right: 0,
              bottom: 0,
              child: BitChordSvgIcon(
                svg: BitChordVectors.infinitySvg(hex),
                width: 12,
                height: 10,
                opacity: color.a,
              ),
            ),
        ],
      ),
    );
  }
}
