import 'package:material_ui/material_ui.dart';

@immutable
class RexonColors extends ThemeExtension<RexonColors> {
  final Color bg;
  final Color surface;
  final Color card;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color briefStart;
  final Color briefMid;
  final Color briefEnd;
  final Color shadow;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;

  const RexonColors({
    required this.bg,
    required this.surface,
    required this.card,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.briefStart,
    required this.briefMid,
    required this.briefEnd,
    required this.shadow,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
  });

  static const light = RexonColors(
    bg: Color(0xFFF2F4F8),
    surface: Color(0xFFFFFFFF),
    card: Color(0xFFF0F3F8),
    border: Color(0xFFE3E8F0),
    textPrimary: Color(0xFF111418),
    textSecondary: Color(0xFF525C6C),
    textMuted: Color(0xFF8792A2),
    accent: Color(0xFF1B6EF3),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE7F0FE),
    briefStart: Color(0xFFE6EEFF),
    briefMid: Color(0xFFF3ECFF),
    briefEnd: Color(0xFFFFFFFF),
    shadow: Color(0x0D0F172A),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    info: Color(0xFF0284C7),
  );

  static const dark = RexonColors(
    bg: Color(0xFF000000),
    surface: Color(0xFF17171B),
    card: Color(0xFF232329),
    border: Color(0xFF2E2E36),
    textPrimary: Color(0xFFFAFAFC),
    textSecondary: Color(0xFFB3B8C4),
    textMuted: Color(0xFF818896),
    accent: Color(0xFF2B76F6),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFF182948),
    briefStart: Color(0xFF122344),
    briefMid: Color(0xFF17223D),
    briefEnd: Color(0xFF17171B),
    shadow: Color(0x40000000),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    info: Color(0xFF38BDF8),
  );

  @override
  RexonColors copyWith({
    Color? bg,
    Color? surface,
    Color? card,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? briefStart,
    Color? briefMid,
    Color? briefEnd,
    Color? shadow,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
  }) {
    return RexonColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      card: card ?? this.card,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      briefStart: briefStart ?? this.briefStart,
      briefMid: briefMid ?? this.briefMid,
      briefEnd: briefEnd ?? this.briefEnd,
      shadow: shadow ?? this.shadow,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
    );
  }

  @override
  RexonColors lerp(ThemeExtension<RexonColors>? other, double t) {
    if (other is! RexonColors) return this;
    return RexonColors(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      briefStart: Color.lerp(briefStart, other.briefStart, t)!,
      briefMid: Color.lerp(briefMid, other.briefMid, t)!,
      briefEnd: Color.lerp(briefEnd, other.briefEnd, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
    );
  }
}

extension RexonThemeContext on BuildContext {
  RexonColors get rx => Theme.of(this).extension<RexonColors>() ?? RexonColors.dark;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

class OneUiCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Gradient? gradient;
  final double radius;
  final VoidCallback? onTap;
  final BorderSide? border;

  const OneUiCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.color,
    this.gradient,
    this.radius = 24,
    this.onTap,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final dark = context.isDark;
    final dec = BoxDecoration(
      color: gradient == null ? (color ?? rx.surface) : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: border != null
          ? Border.fromBorderSide(border!)
          : (dark
              ? Border.all(
                  color: Colors.white.withValues(alpha: 0.06),
                  width: 0.7,
                )
              : null),
      boxShadow: dark
          ? null
          : [
              BoxShadow(
                color: rx.shadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
    );

    final inner = Container(
      margin: margin,
      decoration: dec,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );

    if (onTap == null) return inner;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: inner,
      ),
    );
  }
}

class AppTheme {
  static const String bodyFont = 'GoogleSans';
  static const String headerFont = 'GoogleSans';
  static const String monoFont = 'JetBrainsMono';

  // Semantic accents
  static const Color successGreen = Color(0xFF22C55E);
  static const Color warningAmber = Color(0xFFF59E0B);
  static const Color errorRed = Color(0xFFEF4444);
  static const Color primaryViolet = Color(0xFF1B6EF3);
  static const Color primaryLight = Color(0xFF4C8DF6);
  static const Color accentCyan = Color(0xFF38BDF8);
  static const Color accentPurple = Color(0xFF8B5CF6);

  // Legacy aliases kept neutral for compatibility during/after refactor
  static const Color bgDark = Color(0xFF010101);
  static const Color surfaceDark = Color(0xFF17191F);
  static const Color cardDark = Color(0xFF222630);
  static const Color borderDark = Color(0xFF2C313D);
  static const Color cardLighter = Color(0xFF525C6C);
  static const Color textPrimary = Color(0xFFF4F6FA);
  static const Color textSecondary = Color(0xFFA2ACBC);
  static const Color textMuted = Color(0xFF6E7787);

  static const double cardRadius = 24.0;
  static const double tileRadius = 18.0;

  static TextStyle headerStyle({
    double fontSize = 19,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double letterSpacing = -0.35,
  }) {
    return TextStyle(
      fontFamily: headerFont,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
    );
  }

  static ThemeData get lightTheme => _buildTheme(Brightness.light, RexonColors.light);
  static ThemeData get darkTheme => _buildTheme(Brightness.dark, RexonColors.dark);

  static ThemeData _buildTheme(Brightness brightness, RexonColors rx) {
    final isDark = brightness == Brightness.dark;

    final baseTextTheme = TextTheme(
      displayLarge: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      displayMedium: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      displaySmall: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      headlineLarge: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      headlineMedium: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      headlineSmall: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      titleLarge: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w700, color: rx.textPrimary),
      titleMedium: TextStyle(fontFamily: headerFont, fontWeight: FontWeight.w600, color: rx.textPrimary),
      titleSmall: TextStyle(fontFamily: bodyFont, fontWeight: FontWeight.w600, color: rx.textPrimary),
      bodyLarge: TextStyle(fontFamily: bodyFont, color: rx.textPrimary),
      bodyMedium: TextStyle(fontFamily: bodyFont, color: rx.textPrimary),
      bodySmall: TextStyle(fontFamily: bodyFont, color: rx.textSecondary),
      labelLarge: TextStyle(fontFamily: bodyFont, fontWeight: FontWeight.w600, color: rx.textPrimary),
      labelMedium: TextStyle(fontFamily: bodyFont, fontWeight: FontWeight.w500, color: rx.textSecondary),
      labelSmall: TextStyle(fontFamily: bodyFont, color: rx.textMuted),
    );

    final colorScheme = isDark
        ? ColorScheme.dark(
            primary: rx.accent,
            secondary: rx.info,
            surface: rx.surface,
            error: rx.danger,
            onPrimary: rx.onAccent,
            onSecondary: Colors.black,
            onSurface: rx.textPrimary,
            onError: Colors.white,
          )
        : ColorScheme.light(
            primary: rx.accent,
            secondary: rx.info,
            surface: rx.surface,
            error: rx.danger,
            onPrimary: rx.onAccent,
            onSecondary: Colors.white,
            onSurface: rx.textPrimary,
            onError: Colors.white,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: bodyFont,
      textTheme: baseTextTheme,
      scaffoldBackgroundColor: rx.bg,
      primaryColor: rx.accent,
      colorScheme: colorScheme,
      dividerColor: rx.border,
      extensions: [rx],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: rx.bg,
        elevation: 0,
        centerTitle: false,
        scrolledUnderElevation: 0,
        iconTheme: IconThemeData(color: rx.textPrimary),
        titleTextStyle: TextStyle(
          fontFamily: headerFont,
          color: rx.textPrimary,
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: rx.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: isDark
              ? BorderSide(
                  color: Colors.white.withValues(alpha: 0.06),
                  width: 0.7,
                )
              : BorderSide.none,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: rx.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: isDark
              ? BorderSide(
                  color: Colors.white.withValues(alpha: 0.09),
                  width: 0.8,
                )
              : BorderSide.none,
        ),
        titleTextStyle: TextStyle(
          fontFamily: headerFont,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: rx.textPrimary,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: rx.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: rx.card,
        hintStyle: TextStyle(fontFamily: bodyFont, color: rx.textMuted, fontSize: 13.5),
        labelStyle: TextStyle(fontFamily: bodyFont, color: rx.textSecondary, fontSize: 13.5),
        prefixIconColor: rx.textSecondary,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: rx.border.withValues(alpha: 0.6), width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: rx.accent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: rx.danger, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: rx.accent,
          foregroundColor: rx.onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontFamily: bodyFont,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: rx.textPrimary,
          side: BorderSide(color: rx.border, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontFamily: bodyFont,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: rx.accent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontFamily: bodyFont,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: rx.card,
          selectedBackgroundColor: rx.accent,
          selectedForegroundColor: rx.onAccent,
          foregroundColor: rx.textSecondary,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
          textStyle: const TextStyle(
            fontFamily: bodyFont,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: rx.card,
        selectedColor: rx.accentSoft,
        labelStyle: TextStyle(fontFamily: bodyFont, fontSize: 12.5, color: rx.textPrimary),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: rx.accent,
        foregroundColor: rx.onAccent,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: rx.surface,
        elevation: 0,
        height: 70,
        indicatorColor: rx.accentSoft,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final activeColor = isDark ? const Color(0xFF6BA6FF) : rx.accent;
          if (states.contains(WidgetState.selected)) {
            return TextStyle(
              fontFamily: bodyFont,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: activeColor,
            );
          }
          return TextStyle(
            fontFamily: bodyFont,
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: rx.textMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final activeColor = isDark ? const Color(0xFF6BA6FF) : rx.accent;
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: activeColor, size: 22);
          }
          return IconThemeData(color: rx.textMuted, size: 21);
        }),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: isDark ? const Color(0xFFF4F6FA) : const Color(0xFF1F242D),
        contentTextStyle: TextStyle(
          fontFamily: bodyFont,
          color: isDark ? Colors.black : Colors.white,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );
  }
}
