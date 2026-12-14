import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/charts.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/insights/pulse_widgets.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Pantalla principal: ingresos de hoy, semana y mes, ventas de los últimos
/// 7 días, últimos movimientos y accesos a Cobrar y al asistente.
class DashboardPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final overview = ref.watch(overviewProvider);
    final recent = ref.watch(recentChargesProvider);
    final businessName = session.business?.name ?? 'Tu negocio';

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.refreshSales();
            try {
              await ref.read(overviewProvider.future);
            } on Exception {
              // El aviso de error ya se muestra en la pantalla.
            }
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              Space.page,
              Space.md,
              Space.page,
              Space.xxxl,
            ),
            children: [
              _Header(
                businessName: businessName,
                userName: session.user?.fullName ?? '',
              ),
              const SizedBox(height: Space.lg),
              // Si falla una actualización se conservan las cifras, con aviso.
              if (overview.hasValue && overview.hasError) ...[
                NoticeBox(
                  'Estas cifras pueden no estar al día. '
                  '${errorMessage(overview.error!)}',
                  icon: Icons.cloud_off_rounded,
                  actionLabel: 'Actualizar',
                  onAction: ref.refreshSales,
                ),
                const SizedBox(height: Space.md),
              ],
              switch (overview) {
                AsyncValue(hasValue: true, :final value?) => _Body(
                  overview: value,
                ),
                AsyncError(:final error) => FCard(
                  child: ErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(overviewProvider),
                  ),
                ),
                _ => const Column(
                  children: [
                    LoadingBox(height: 170),
                    SizedBox(height: Space.md),
                    LoadingBox(height: 140),
                  ],
                ),
              },
              const SizedBox(height: Space.lg),
              const PulseSection(),
              const SizedBox(height: Space.lg),
              const _AssistantCard(),
              const SizedBox(height: Space.lg),
              SectionTitle(
                'Últimos movimientos',
                action: 'Ver todo',
                onAction: () => context.go(Routes.activity),
              ),
              FCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.md,
                  vertical: Space.xs,
                ),
                child: switch (recent) {
                  AsyncValue(hasValue: true, :final value?)
                      when value.isEmpty =>
                    EmptyState(
                      icon: Icons.qr_code_2_rounded,
                      title: 'Aún no hay cobros',
                      message:
                          'Genera tu primer QR CoDi y aquí verás '
                          'cada venta.',
                      actionLabel: 'Cobrar',
                      onAction: () => context.push(Routes.newCharge),
                    ),
                  AsyncValue(hasValue: true, :final value?) => Column(
                    children: [
                      for (final ch in value)
                        ChargeTile(
                          charge: ch,
                          onTap: () => context.push(Routes.chargeDetail(ch.id)),
                        ),
                    ],
                  ),
                  AsyncError(:final error) => ErrorView(
                    error: error,
                    onRetry: () => ref.invalidate(recentChargesProvider),
                  ),
                  _ => const Padding(
                    padding: EdgeInsets.all(Space.xxl),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const new({required this.businessName, required this.userName});

  final String businessName;
  final String userName;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Row(
      children: [
        Semantics(
          button: true,
          label: 'Perfil y configuración',
          onTap: () => context.push(Routes.profile),
          excludeSemantics: true,
          child: Tooltip(
            message: 'Perfil y configuración',
            child: InkWell(
              onTap: () => context.push(Routes.profile),
              borderRadius: BorderRadius.circular(Radii.md),
              child: InitialsAvatar(
                userName.isEmpty ? businessName : userName,
                size: 48,
                dark: true,
              ),
            ),
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(greeting(), style: context.text.labelSmall),
              Text(
                businessName,
                style: context.text.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Estadísticas',
          onPressed: () => context.push(Routes.stats),
          style: IconButton.styleFrom(backgroundColor: c.card),
          icon: const Icon(Icons.insights_rounded),
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const new({required this.overview});

  final Overview overview;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final today = overview.today;
    final diff = today.count - overview.yesterday.count;
    return Column(
      children: [
        // Tarjeta principal: ingresos confirmados de hoy.
        FCard(
          color: c.hero,
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ingresos de hoy',
                style: context.text.labelMedium?.copyWith(
                  color: c.onHero.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: Space.xs),
              AmountText(
                today.totalCents,
                style: context.text.displayMedium?.copyWith(color: c.onHero),
              ),
              const SizedBox(height: Space.xs),
              Text(
                today.count == 0
                    ? 'Sin ventas confirmadas hoy'
                    : '${today.count} '
                          '${today.count == 1 ? 'venta' : 'ventas'} · '
                          'ticket prom. ${formatMxn(today.averageTicketCents)}',
                style: context.text.bodySmall?.copyWith(
                  color: c.onHero.withValues(alpha: 0.7),
                ),
              ),
              if (today.simulatedCount > 0) ...[
                const SizedBox(height: Space.xs),
                Text(
                  countLabel(
                    today.simulatedCount,
                    'cobro simulado',
                    'cobros simulados',
                    prefix: 'Incluye ',
                  ),
                  style: context.text.labelSmall?.copyWith(color: c.warning),
                ),
              ],
              const SizedBox(height: Space.lg),
              FilledButton.icon(
                onPressed: () => context.push(Routes.newCharge),
                style: FilledButton.styleFrom(
                  backgroundColor: c.positive,
                  foregroundColor: c.onPositive,
                  minimumSize: const Size.fromHeight(54),
                ),
                icon: const Icon(Icons.qr_code_2_rounded),
                label: const Text('Cobrar'),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.md),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: FCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Esta semana', style: context.text.labelMedium),
                      const SizedBox(height: Space.xs),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: AmountText(
                          overview.week.totalCents,
                          style: context.text.headlineSmall,
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: Space.md),
                      MiniBars(
                        values: [
                          for (final d in overview.last7Days) d.totalCents,
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: FCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cobros hoy', style: context.text.labelMedium),
                      const SizedBox(height: Space.xs),
                      Text('${today.count}', style: context.text.headlineSmall),
                      Text(
                        diff == 0
                            ? 'Igual que ayer'
                            : '${diff > 0 ? '↑' : '↓'} ${diff.abs()} vs. ayer',
                        style: context.text.labelSmall?.copyWith(
                          color: diff >= 0 ? c.positiveText : c.dangerText,
                        ),
                      ),
                      const Spacer(),
                      const SizedBox(height: Space.md),
                      Text('Este mes', style: context.text.labelSmall),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatMxn(overview.month.totalCents),
                          style: context.text.titleSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (overview.pendingCharges > 0) ...[
          const SizedBox(height: Space.md),
          FCard(
            color: c.warningSoft,
            onTap: () => context.go(Routes.activity),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, color: c.warning),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Text(
                    countLabel(
                      overview.pendingCharges,
                      'cobro pendiente',
                      'cobros pendientes',
                      suffix: ' de pago',
                    ),
                    style: context.text.titleSmall,
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.muted),
              ],
            ),
          ),
        ],
        const SizedBox(height: Space.md),
        FCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Sin datos, el texto corto encogía la tarjeta.
              const SizedBox(width: double.infinity),
              Text('Ventas de 7 días', style: context.text.titleSmall),
              const SizedBox(height: Space.md),
              if (!overview.hasData)
                Text(
                  'Cuando recibas pagos verás aquí la tendencia diaria.',
                  style: context.text.bodySmall,
                )
              else
                BarSeriesChart(
                  height: 150,
                  points: [
                    for (final d in overview.last7Days)
                      (label: _weekdayShort(d.label), value: d.totalCents),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String _weekdayShort(String isoDate) {
  final d = DateTime.tryParse(isoDate);
  if (d == null) return isoDate;
  const names = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  return names[d.weekday - 1];
}

class _AssistantCard extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return FCard(
      color: c.positiveSoft,
      onTap: () => context.go(Routes.assistant),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.positive,
              borderRadius: BorderRadius.circular(Radii.md),
            ),
            child: Icon(Icons.auto_awesome_rounded, color: c.onPositive),
          ),
          const SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pregúntale a tu asistente',
                  style: context.text.titleSmall,
                ),
                Text(
                  '“¿Cuánto vendí esta semana?”',
                  style: context.text.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: c.muted),
        ],
      ),
    );
  }
}
