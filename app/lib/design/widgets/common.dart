import 'package:finova_ai/core/network/api_exception.dart';
import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Logotipo tipográfico de FINOVA AI: marca cuadrada con tres barras
/// ascendentes y el nombre en Inter 700.
class FinovaLogo extends StatelessWidget {
  const new({super.key, this.size = 32, this.showName = true});

  final double size;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final markBg = isDark ? c.positive : FinovaPalette.ink;
    final barColor = isDark ? FinovaPalette.canvasDark : FinovaPalette.white;
    final mark = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: markBg,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      padding: EdgeInsets.all(size * 0.24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (i, h) in [0.45, 0.7, 1.0].indexed)
            Container(
              width: size * 0.12,
              height: size * 0.52 * h,
              decoration: BoxDecoration(
                color: i == 2 && !isDark ? FinovaPalette.mint : barColor,
                borderRadius: BorderRadius.circular(size),
              ),
            ),
        ],
      ),
    );
    if (!showName) return mark;
    return Semantics(
      label: 'FINOVA AI',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          SizedBox(width: size * 0.35),
          Text(
            'FINOVA AI',
            style: context.text.titleMedium?.copyWith(
              fontSize: size * 0.5,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta base (radio 24, sin sombra en oscuro, sombra suave en claro).
class FCard extends StatelessWidget {
  const new({
    required this.child,
    super.key,
    this.padding = const EdgeInsets.all(Space.lg),
    this.color,
    this.onTap,
    this.radius = Radii.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: color ?? c.card,
      borderRadius: BorderRadius.circular(radius),
      shadowColor: Colors.black.withValues(alpha: 0.06),
      elevation: isDark || color != null ? 0 : 1,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Franja visible en todas las pantallas mientras el backend está en modo
/// SIMULACIÓN: ningún cobro mueve dinero real.
class SimulationBanner extends StatelessWidget {
  const new({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Semantics(
      container: true,
      label: 'Modo simulación. Los cobros no mueven dinero real.',
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: Space.lg,
          vertical: compact ? 6 : Space.sm,
        ),
        color: c.warningSoft,
        child: ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.science_outlined, size: 16, color: c.warningText),
              const SizedBox(width: Space.sm),
              Flexible(
                child: Text(
                  'SIMULACIÓN · Los cobros no mueven dinero real',
                  style: context.text.labelMedium?.copyWith(
                    color: c.warningText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Etiqueta de estado de un cobro.
class StatusChip extends StatelessWidget {
  const new(this.status, {super.key, this.reason});

  final ChargeStatus status;

  /// Motivo del estado. Uno desconocido muestra solo el estado.
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final (bg, fg) = switch (status) {
      ChargeStatus.succeeded => (c.positiveSoft, c.positiveText),
      ChargeStatus.pending => (c.warningSoft, c.warningText),
      ChargeStatus.failed => (c.dangerSoft, c.dangerText),
      ChargeStatus.cancelled => (c.cardAlt, c.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        switch (reason) {
          'expired' => 'Expirado',
          'expired_unverified' => 'Por verificar',
          'partial_payment' => 'Pago parcial',
          _ => status.label,
        },
        style: context.text.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Monto grande con los centavos atenuados: $1,250.00
class AmountText extends StatelessWidget {
  const new(
    this.cents, {
    super.key,
    this.style,
    this.centsColor,
    this.prefix = '',
  });

  final int cents;
  final TextStyle? style;
  final Color? centsColor;
  final String prefix;

  @override
  Widget build(BuildContext context) {
    final base = style ?? context.text.displayMedium!;
    final text = prefix + formatMxn(cents);
    final dot = text.lastIndexOf('.');
    // Si no cabe (pantalla angosta o letra grande) se encoge: un monto
    // cortado se lee como otra cantidad.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: dot < 0 ? text : text.substring(0, dot)),
            if (dot >= 0)
              TextSpan(
                text: text.substring(dot),
                style: TextStyle(
                  color: centsColor ?? base.color?.withValues(alpha: 0.65),
                ),
              ),
          ],
        ),
        style: base.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        maxLines: 1,
        softWrap: false,
      ),
    );
  }
}

class InitialsAvatar extends StatelessWidget {
  const new(this.name, {super.key, this.size = 40, this.dark});

  final String name;
  final double size;
  final bool? dark;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final isDark = dark ?? false;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isDark ? c.hero : c.cardAlt,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Text(
        initials(name),
        style: context.text.titleSmall?.copyWith(
          fontSize: size * 0.34,
          color: isDark ? c.onHero : c.text,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const new(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.sm, top: Space.xs),
      child: Row(
        children: [
          Expanded(child: Text(title, style: context.text.titleMedium)),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// Estado vacío con ícono, título y una acción opcional.
class EmptyState extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.message,
    super.key,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xxl),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: c.positiveSoft,
              borderRadius: BorderRadius.circular(Radii.lg),
            ),
            child: Icon(icon, color: c.positive),
          ),
          const SizedBox(height: Space.md),
          Text(title, style: context.text.titleMedium),
          const SizedBox(height: Space.xs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: Space.lg),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(minimumSize: const Size(180, 48)),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mensaje de error con botón para reintentar.
class ErrorView extends StatelessWidget {
  const new({required this.error, super.key, this.onRetry});

  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final message = errorMessage(error);
    final c = context.finova;
    return Padding(
      padding: const EdgeInsets.all(Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off_rounded, color: c.muted, size: 32),
          const SizedBox(height: Space.md),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: Space.md),
            OutlinedButton(
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(minimumSize: const Size(160, 48)),
              child: const Text('Reintentar'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Esqueleto de carga para tarjetas.
class LoadingBox extends StatelessWidget {
  const new({super.key, this.height = 120});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: context.finova.card,
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      alignment: Alignment.center,
      child: const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2.4),
      ),
    );
  }
}

/// Fila de un cobro en listas.
class ChargeTile extends StatelessWidget {
  const new({required this.charge, super.key, this.onTap});

  final Charge charge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final ok = charge.status == ChargeStatus.succeeded;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: ok ? c.positiveSoft : c.cardAlt,
                borderRadius: BorderRadius.circular(Radii.sm + 2),
              ),
              child: Icon(
                ok ? Icons.south_west_rounded : Icons.qr_code_2_rounded,
                size: 20,
                color: ok ? c.positive : c.muted,
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    charge.displayConcept,
                    style: context.text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${charge.isSimulated ? 'Simulado' : 'CoDi'} · '
                    '${formatDateTime(charge.createdAt)}',
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Space.sm),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${ok ? '+' : ''}${formatMxn(charge.amountCents)}',
                  style: context.text.titleSmall?.copyWith(
                    color: ok ? c.positiveText : c.text,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 4),
                StatusChip(charge.status, reason: charge.statusReason),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Muestra un error de la API en un SnackBar.
void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(errorMessage(error)),
        duration: const Duration(seconds: 8),
        showCloseIcon: true,
      ),
    );
}

/// Texto para el usuario: nunca muestra la excepción cruda.
String errorMessage(Object error) =>
    error is ApiException ? error.message : 'Algo salió mal. Intenta de nuevo.';

/// Aviso dentro de la pantalla. Los SnackBar quedan tapados por las hojas
/// inferiores, y lo importante de un cobro no debe desaparecer solo.
class NoticeBox extends StatelessWidget {
  const new(
    this.message, {
    super.key,
    this.icon = Icons.info_outline_rounded,
    this.danger = false,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final bool danger;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final fg = danger ? c.dangerText : c.warningText;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: danger ? c.dangerSoft : c.warningSoft,
          borderRadius: BorderRadius.circular(Radii.md),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: fg),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message,
                    style: context.text.bodyMedium?.copyWith(color: fg),
                  ),
                  if (actionLabel != null)
                    TextButton(
                      onPressed: onAction,
                      style: TextButton.styleFrom(
                        foregroundColor: fg,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(48, 48),
                      ),
                      child: Text(actionLabel!),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
