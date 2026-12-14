import 'package:finova_ai/design/tokens.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Temas Material 3 de FINOVA AI.
abstract final class AppTheme {
  static ThemeData get light => _build(Brightness.light, FinovaColors.light);
  static ThemeData get dark => _build(Brightness.dark, FinovaColors.dark);

  /// Las pruebas lo apagan: Inter se descarga de internet.
  @visibleForTesting
  static bool useInter = true;

  /// Tipografía Inter. Escala: display 40/700, títulos 22/700, cuerpo 15/500.
  static TextTheme _text(Color fg, Color muted) {
    final base = useInter ? GoogleFonts.interTextTheme() : const TextTheme();
    TextStyle s(double size, FontWeight w, {double ls = 0, Color? c}) {
      final style = TextStyle(
        fontSize: size,
        fontWeight: w,
        letterSpacing: ls,
        color: c ?? fg,
        height: 1.2,
      );
      return useInter ? GoogleFonts.inter(textStyle: style) : style;
    }

    return base.copyWith(
      displayLarge: s(44, FontWeight.w800, ls: -1.6),
      displayMedium: s(36, FontWeight.w800, ls: -1.2),
      displaySmall: s(30, FontWeight.w700, ls: -0.8),
      headlineMedium: s(26, FontWeight.w700, ls: -0.6),
      headlineSmall: s(22, FontWeight.w700, ls: -0.4),
      titleLarge: s(18, FontWeight.w700, ls: -0.2),
      titleMedium: s(15, FontWeight.w600),
      titleSmall: s(13, FontWeight.w600),
      bodyLarge: s(15, FontWeight.w500),
      bodyMedium: s(14, FontWeight.w500),
      bodySmall: s(12, FontWeight.w500, c: muted),
      labelLarge: s(15, FontWeight.w600),
      labelMedium: s(12, FontWeight.w600, c: muted),
      labelSmall: s(11, FontWeight.w600, ls: 0.2, c: muted),
    );
  }

  static ThemeData _build(Brightness b, FinovaColors c) {
    final isDark = b == Brightness.dark;
    final primary = isDark ? c.positive : FinovaPalette.ink;
    final onPrimary = isDark ? FinovaPalette.canvasDark : FinovaPalette.white;
    final scheme = ColorScheme(
      brightness: b,
      primary: primary,
      onPrimary: onPrimary,
      secondary: c.positive,
      onSecondary: c.onPositive,
      error: c.danger,
      onError: FinovaPalette.white,
      surface: c.card,
      onSurface: c.text,
      surfaceContainerHighest: c.cardAlt,
      outline: c.line,
      outlineVariant: c.line,
    );
    final text = _text(c.text, c.muted);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.lg),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.canvas,
      textTheme: text,
      extensions: [c],
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: c.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: text.titleMedium,
        foregroundColor: c.text,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          minimumSize: const Size.fromHeight(54),
          shape: shape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          backgroundColor: c.card,
          minimumSize: const Size.fromHeight(54),
          side: BorderSide(color: c.line),
          shape: shape,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.text,
          textStyle: text.titleSmall,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: Space.lg,
        ),
        labelStyle: text.bodyMedium?.copyWith(color: c.muted),
        hintStyle: text.bodyMedium?.copyWith(color: c.muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide(color: c.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide(color: c.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide(color: c.text, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.md),
          borderSide: BorderSide(color: c.danger),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? c.cardAlt : FinovaPalette.ink,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: isDark ? c.text : FinovaPalette.white,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.md),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.card,
        selectedColor: primary,
        labelStyle: text.titleSmall,
        secondaryLabelStyle: text.titleSmall?.copyWith(color: onPrimary),
        side: BorderSide(color: c.line),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.positive : c.line,
        ),
        thumbColor: const WidgetStatePropertyAll(FinovaPalette.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.positive),
    );
  }
}
