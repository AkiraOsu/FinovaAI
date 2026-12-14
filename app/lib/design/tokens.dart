import 'package:material_ui/material_ui.dart';

/// Paletas de FINOVA AI.
/// Claro = propuesta "Fusion": tinta profunda, verde menta y tarjetas bento.
/// Oscuro = propuesta "Midnight": negro profundo, superficies grafito y verde
/// suave para el dinero que entra.
abstract final class FinovaPalette {
  // Fusion (claro)
  static const ink = Color(0xFF0B1220);
  static const mint = Color(0xFF12B886);
  static const mintSoft = Color(0xFFDDF6EC);
  static const mintDeep = Color(0xFF0B8A63);
  static const canvasLight = Color(0xFFF3F4F7);
  static const white = Color(0xFFFFFFFF);
  static const mutedLight = Color(0xFF5B6472);
  static const lineLight = Color(0xFFECEEF2);

  // Midnight (oscuro)
  static const canvasDark = Color(0xFF050507);
  static const surfaceDark = Color(0xFF141418);
  static const surfaceDark2 = Color(0xFF1D1D23);
  static const textDark = Color(0xFFF5F5F7);
  static const mutedDark = Color(0xFF8B8B96);
  static const lineDark = Color(0xFF24242B);
  static const positiveDark = Color(0xFF4ADE9B);

  // Estados
  static const amber = Color(0xFFF59E0B);
  static const amberSoft = Color(0xFFFEF3C7);
  static const red = Color(0xFFE5484D);
  static const redSoft = Color(0xFFFDE8E8);

  // Estados como texto en claro: contraste de 4.5:1 o más sobre blanco y
  // sobre su fondo suave.
  static const mintText = Color(0xFF086B4C);
  static const amberText = Color(0xFF92400E);
  static const redText = Color(0xFFB42318);
}

/// Espaciado en múltiplos de 4.
abstract final class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;
  static const page = 20.0;
}

/// Radios de esquina.
abstract final class Radii {
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 18.0;
  static const card = 24.0;
  static const pill = 999.0;
}

/// Duraciones de animación.
abstract final class Motion {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 280);
  static const stagger = Duration(milliseconds: 40);
}

/// Colores semánticos que Material no cubre. Se leen con
/// `context.finova`.
@immutable
class FinovaColors extends ThemeExtension<FinovaColors> {
  const new({
    required this.canvas,
    required this.card,
    required this.cardAlt,
    required this.hero,
    required this.onHero,
    required this.text,
    required this.muted,
    required this.line,
    required this.positive,
    required this.positiveSoft,
    required this.onPositive,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.positiveText,
    required this.warningText,
    required this.dangerText,
  });

  final Color canvas;
  final Color card;
  final Color cardAlt;

  /// Tarjeta principal del dashboard (tinta en claro, grafito en oscuro).
  final Color hero;
  final Color onHero;
  final Color text;
  final Color muted;
  final Color line;
  final Color positive;
  final Color positiveSoft;
  final Color onPositive;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;

  /// Versiones legibles para texto de los colores de estado.
  final Color positiveText;
  final Color warningText;
  final Color dangerText;

  static const light = FinovaColors(
    canvas: FinovaPalette.canvasLight,
    card: FinovaPalette.white,
    cardAlt: FinovaPalette.canvasLight,
    hero: FinovaPalette.ink,
    onHero: FinovaPalette.white,
    text: FinovaPalette.ink,
    muted: FinovaPalette.mutedLight,
    line: FinovaPalette.lineLight,
    positive: FinovaPalette.mint,
    positiveSoft: FinovaPalette.mintSoft,
    onPositive: FinovaPalette.ink,
    warning: FinovaPalette.amber,
    warningSoft: FinovaPalette.amberSoft,
    danger: FinovaPalette.red,
    dangerSoft: FinovaPalette.redSoft,
    positiveText: FinovaPalette.mintText,
    warningText: FinovaPalette.amberText,
    dangerText: FinovaPalette.redText,
  );

  static const dark = FinovaColors(
    canvas: FinovaPalette.canvasDark,
    card: FinovaPalette.surfaceDark,
    cardAlt: FinovaPalette.surfaceDark2,
    hero: FinovaPalette.surfaceDark2,
    onHero: FinovaPalette.textDark,
    text: FinovaPalette.textDark,
    muted: FinovaPalette.mutedDark,
    line: FinovaPalette.lineDark,
    positive: FinovaPalette.positiveDark,
    positiveSoft: Color(0xFF12291F),
    onPositive: FinovaPalette.canvasDark,
    warning: FinovaPalette.amber,
    warningSoft: Color(0xFF2B2110),
    danger: Color(0xFFFF6B6B),
    dangerSoft: Color(0xFF2E1414),
    positiveText: FinovaPalette.positiveDark,
    warningText: FinovaPalette.amber,
    dangerText: Color(0xFFFF6B6B),
  );

  @override
  FinovaColors copyWith({Color? canvas, Color? card}) => FinovaColors(
    canvas: canvas ?? this.canvas,
    card: card ?? this.card,
    cardAlt: cardAlt,
    hero: hero,
    onHero: onHero,
    text: text,
    muted: muted,
    line: line,
    positive: positive,
    positiveSoft: positiveSoft,
    onPositive: onPositive,
    warning: warning,
    warningSoft: warningSoft,
    danger: danger,
    dangerSoft: dangerSoft,
    positiveText: positiveText,
    warningText: warningText,
    dangerText: dangerText,
  );

  @override
  FinovaColors lerp(FinovaColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return FinovaColors(
      canvas: l(canvas, other.canvas),
      card: l(card, other.card),
      cardAlt: l(cardAlt, other.cardAlt),
      hero: l(hero, other.hero),
      onHero: l(onHero, other.onHero),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      line: l(line, other.line),
      positive: l(positive, other.positive),
      positiveSoft: l(positiveSoft, other.positiveSoft),
      onPositive: l(onPositive, other.onPositive),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      positiveText: l(positiveText, other.positiveText),
      warningText: l(warningText, other.warningText),
      dangerText: l(dangerText, other.dangerText),
    );
  }
}

extension FinovaThemeX on BuildContext {
  FinovaColors get finova => Theme.of(this).extension<FinovaColors>()!;
  TextTheme get text => Theme.of(this).textTheme;
}
