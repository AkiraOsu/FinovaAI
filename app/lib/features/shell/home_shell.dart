import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Contenedor con la barra inferior: Inicio, Actividad, Cobrar (central,
/// elevado) y Asistente.
class HomeShell extends ConsumerWidget {
  const new({required this.shell, super.key});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSimulation =
        ref.watch(serverConfigProvider).value?.isSimulation ?? false;
    return Scaffold(
      body: Column(
        children: [
          if (isSimulation)
            const SafeArea(bottom: false, child: SimulationBanner()),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: isSimulation,
              child: shell,
            ),
          ),
        ],
      ),
      bottomNavigationBar: _BottomBar(
        index: shell.currentIndex,
        onTab: (i) =>
            shell.goBranch(i, initialLocation: i == shell.currentIndex),
        onCharge: () => context.push(Routes.newCharge),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const new({required this.index, required this.onTab, required this.onCharge});

  final int index;
  final ValueChanged<int> onTab;
  final VoidCallback onCharge;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 72,
          child: Row(
            children: [
              _NavItem(
                icon: Icons.home_rounded,
                label: 'Inicio',
                selected: index == 0,
                onTap: () => onTab(0),
              ),
              _NavItem(
                icon: Icons.receipt_long_rounded,
                label: 'Actividad',
                selected: index == 1,
                onTap: () => onTab(1),
              ),
              Expanded(child: _ChargeButton(onTap: onCharge)),
              _NavItem(
                icon: Icons.auto_awesome_rounded,
                label: 'Asistente',
                selected: index == 2,
                onTap: () => onTab(2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final color = selected ? c.text : c.muted;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: context.text.labelSmall?.copyWith(
                  color: color,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChargeButton extends StatelessWidget {
  const new({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Semantics(
      button: true,
      label: 'Cobrar',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.translate(
              offset: const Offset(0, -10),
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: c.positive,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  boxShadow: [
                    BoxShadow(
                      color: c.positive.withValues(alpha: 0.35),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.qr_code_2_rounded,
                  color: c.onPositive,
                  size: 28,
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -6),
              child: Text(
                'Cobrar',
                style: context.text.labelSmall?.copyWith(
                  color: c.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
