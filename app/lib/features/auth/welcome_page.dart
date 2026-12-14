import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/legal/privacy_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Bienvenida: propuesta de valor y accesos a registro e inicio de sesión.
class WelcomePage extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xxl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - Space.xxl * 2,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FinovaLogo(),
                    const Spacer(),
                    const SizedBox(height: Space.lg),
                    const ExcludeSemantics(child: _HeroIllustration()),
                    const SizedBox(height: Space.lg),
                    const Spacer(),
                    Text(
                      'Tu negocio, más\nclaro cada día.',
                      style: context.text.displaySmall,
                    ),
                    const SizedBox(height: Space.md),
                    Text(
                      'Cobra con CoDi, controla tus ingresos y pregúntale a tu '
                      'asistente cómo va tu negocio.',
                      style: context.text.bodyLarge?.copyWith(color: c.muted),
                    ),
                    const SizedBox(height: Space.xxl),
                    FilledButton(
                      onPressed: () => context.push(Routes.register),
                      child: const Text('Crear cuenta'),
                    ),
                    const SizedBox(height: Space.md),
                    OutlinedButton(
                      onPressed: () => context.push(Routes.login),
                      child: const Text('Iniciar sesión'),
                    ),
                    const SizedBox(height: Space.sm),
                    const Center(child: PrivacyLink()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Composición de tarjetas que ilustra la app (sin cifras de clientes).
class _HeroIllustration extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return SizedBox(
      height: 190,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 10,
            child: Transform.rotate(
              angle: -0.07,
              child: Container(
                width: 220,
                height: 120,
                padding: const EdgeInsets.all(Space.lg),
                decoration: BoxDecoration(
                  color: c.hero,
                  borderRadius: BorderRadius.circular(Radii.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cobro CoDi',
                      style: context.text.labelSmall?.copyWith(
                        color: c.onHero.withValues(alpha: 0.7),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          color: c.onHero,
                          size: 36,
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: Container(
                            height: 10,
                            decoration: BoxDecoration(
                              color: c.positive,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 10,
            child: Transform.rotate(
              angle: 0.05,
              child: FCard(
                child: SizedBox(
                  width: 140,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ventas', style: context.text.labelSmall),
                      const SizedBox(height: Space.sm),
                      const SizedBox(height: 36, child: _StaticBars()),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StaticBars extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    const heights = [0.3, 0.5, 0.4, 0.7, 0.55, 1.0];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, h) in heights.indexed) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: 36 * h,
              decoration: BoxDecoration(
                color: i == heights.length - 1 ? c.positive : c.line,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
