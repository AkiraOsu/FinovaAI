import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/smart_models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/charts.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/charge/charge_confirm_sheet.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _suggestions = [
  '¿Cómo va mi negocio?',
  'Cobra 185 pesos por dos cafés y un sándwich',
  r'Quiero vender $5,000 esta semana',
  '¿Cuál fue mi mejor día este mes?',
  'Compara esta semana con la pasada',
];

/// La conversación incluye ventas del negocio: se borra al cambiar de cuenta.
final _userIdProvider = Provider<String?>(
  (ref) => ref.watch(sessionProvider.select((s) => s.user?.id)),
);

/// Propuestas que el comerciante ya confirmó en esta sesión.
class ConfirmedProposals extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(_userIdProvider);
    return const {};
  }

  void add(String id) {
    if (ref.mounted) state = {...state, id};
  }
}

final confirmedProposalsProvider =
    NotifierProvider<ConfirmedProposals, Set<String>>(ConfirmedProposals.new);

/// Conversación de la sesión actual con el asistente.
class AssistantController extends Notifier<List<AssistantMessage>> {
  @override
  List<AssistantMessage> build() {
    ref.watch(_userIdProvider);
    _busy = false;
    return const [];
  }

  bool _busy = false;
  bool get busy => _busy;

  Future<void> ask(String question) async {
    final q = question.trim();
    if (q.isEmpty || _busy) return;
    final history = state;
    _busy = true;
    state = [...state, AssistantMessage(role: 'user', text: q)];
    try {
      final reply = await ref.read(insightsRepositoryProvider).ask(q, history);
      // "Nueva conversación" o cerrar sesión descartan la respuesta en curso.
      if (!ref.mounted) return;
      state = [...state, reply];
    } on Exception catch (e) {
      if (!ref.mounted) return;
      state = [
        ...state,
        AssistantMessage(
          role: 'assistant',
          text: 'No pude responder. ${errorMessage(e)}',
          source: 'error',
        ),
      ];
    } finally {
      if (ref.mounted) {
        _busy = false;
        ref.notifyListeners();
      }
    }
  }
}

final assistantProvider =
    NotifierProvider<AssistantController, List<AssistantMessage>>(
      AssistantController.new,
    );

class AssistantPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends ConsumerState<AssistantPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? text]) async {
    final q = text ?? _input.text;
    _input.clear();
    final done = ref.read(assistantProvider.notifier).ask(q);
    _scrollToEnd();
    await done;
    _scrollToEnd();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent + 200,
          duration: Motion.base,
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(assistantProvider);
    final busy = ref.read(assistantProvider.notifier).busy;
    final user = ref.watch(sessionProvider).user;
    final c = context.finova;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.page,
                Space.md,
                Space.page,
                0,
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c.positive,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: c.onPositive,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Text('Asistente', style: context.text.titleMedium),
                  const Spacer(),
                  if (messages.isNotEmpty)
                    IconButton(
                      tooltip: 'Nueva conversación',
                      onPressed: () => ref.invalidate(assistantProvider),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                ],
              ),
            ),
            Expanded(
              child: messages.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.all(Space.page),
                      children: [
                        const SizedBox(height: Space.lg),
                        Text(
                          '¿En qué te ayudo hoy'
                          '${user == null ? '' : ', ${user.firstName}'}?',
                          style: context.text.headlineMedium,
                        ),
                        const SizedBox(height: Space.sm),
                        Text(
                          'Respondo con los cobros registrados en FINOVA y '
                          'preparo cobros o metas que tú confirmas. Si un '
                          'dato no está registrado, te lo digo.',
                          style: context.text.bodyMedium?.copyWith(
                            color: c.muted,
                          ),
                        ),
                        const SizedBox(height: Space.xxl),
                        for (final s in _suggestions)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.sm),
                            child: FCard(
                              onTap: () => _send(s),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      s,
                                      style: context.text.titleSmall,
                                    ),
                                  ),
                                  Icon(
                                    Icons.arrow_outward_rounded,
                                    size: 18,
                                    color: c.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(Space.page),
                      itemCount: messages.length + (busy ? 1 : 0),
                      itemBuilder: (_, i) => i == messages.length
                          ? const _Typing()
                          : _Bubble(message: messages[i]),
                    ),
            ),
            _Composer(controller: _input, busy: busy, onSend: _send),
          ],
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const new({required this.message});

  final AssistantMessage message;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final user = message.isUser;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.md),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * (user ? 0.78 : 0.92),
        ),
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: user ? c.hero : c.card,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(Radii.lg),
            topRight: const Radius.circular(Radii.lg),
            bottomLeft: Radius.circular(user ? Radii.lg : 4),
            bottomRight: Radius.circular(user ? 4 : Radii.lg),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.text,
              style: context.text.bodyLarge?.copyWith(
                color: user ? c.onHero : c.text,
              ),
            ),
            for (final p in message.proposals) ...[
              const SizedBox(height: Space.md),
              _ProposalCard(proposal: p),
            ],
            for (final chart in message.charts) ...[
              const SizedBox(height: Space.lg),
              Text(chart.title, style: context.text.labelMedium),
              const SizedBox(height: Space.sm),
              if (chart.type == 'line')
                LineSeriesChart(
                  points: chart.points,
                  unit: chart.unit,
                  height: 150,
                )
              else
                BarSeriesChart(
                  points: chart.points,
                  unit: chart.unit,
                  height: 150,
                ),
            ],
            if (message.source == 'rules') ...[
              const SizedBox(height: Space.sm),
              Text(
                'Respuesta automática sin IA, calculada con tus cobros.',
                style: context.text.labelSmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Typing extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(Space.lg),
        decoration: BoxDecoration(
          color: context.finova.card,
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: Space.sm),
            Text('Revisando tus ventas…', style: context.text.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const new({
    required this.controller,
    required this.busy,
    required this.onSend,
  });

  final TextEditingController controller;
  final bool busy;
  final ValueChanged<String?> onSend;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        Space.page,
        Space.sm,
        Space.page,
        Space.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              enabled: !busy,
              maxLength: 500,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSend(null),
              decoration: const InputDecoration(
                hintText: 'Pregunta o pide un cobro…',
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: Space.sm),
          IconButton.filled(
            tooltip: 'Enviar',
            onPressed: busy ? null : () => onSend(null),
            style: IconButton.styleFrom(
              backgroundColor: c.hero,
              foregroundColor: c.onHero,
              minimumSize: const Size(50, 50),
            ),
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta de confirmación de SmartFlow. El cobro o la meta solo existen
/// después de que el comerciante toca "Confirmar".
class _ProposalCard extends ConsumerStatefulWidget {
  const new({required this.proposal});

  final Proposal proposal;

  @override
  ConsumerState<_ProposalCard> createState() => _ProposalCardState();
}

class _ProposalCardState extends ConsumerState<_ProposalCard> {
  bool _busy = false;

  Future<void> _confirm() async {
    if (_busy) return;
    setState(() => _busy = true);
    final p = widget.proposal;
    // La tarjeta puede salir de la pantalla mientras el servidor responde.
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = ref.read(confirmedProposalsProvider.notifier);
    try {
      switch (p) {
        case ChargeProposal():
          final created = await confirmAndCreateCharge(
            context,
            amountCents: p.amountCents,
            concept: p.concept,
            idempotencyKey: p.id,
            proposalId: p.id,
            replaceRoute: false,
          );
          if (created) confirmed.add(p.id);
        case GoalProposal():
          await ref.read(goalsRepositoryProvider).set(p.period, p.targetCents);
          refreshSalesData(container);
          confirmed.add(p.id);
      }
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final p = widget.proposal;
    final done = ref.watch(confirmedProposalsProvider).contains(p.id);
    final (icon, title, amount, detail) = switch (p) {
      ChargeProposal() => (
        Icons.qr_code_2_rounded,
        'Cobro CoDi',
        p.amountCents,
        p.concept.isEmpty ? 'Sin concepto' : p.concept,
      ),
      GoalProposal() => (
        Icons.flag_rounded,
        'Meta ${p.period.adjective}',
        p.targetCents,
        p.period.label,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(Space.md),
      decoration: BoxDecoration(
        color: c.cardAlt,
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: c.positive),
              const SizedBox(width: Space.xs),
              Text(title, style: context.text.labelMedium),
            ],
          ),
          const SizedBox(height: Space.xs),
          Text(formatMxn(amount), style: context.text.headlineSmall),
          Text(detail, style: context.text.bodyMedium),
          if (p is ChargeProposal && p.items.isNotEmpty)
            for (final i in p.items)
              Text(
                '${i.quantity} × ${formatMxn(i.unitPriceCents)} '
                '${i.description}',
                style: context.text.bodySmall?.copyWith(color: c.muted),
              ),
          const SizedBox(height: Space.md),
          if (done)
            Row(
              children: [
                Icon(Icons.check_circle_rounded, size: 18, color: c.positive),
                const SizedBox(width: Space.xs),
                Text(
                  p is ChargeProposal ? 'Cobro generado' : 'Meta guardada',
                  style: context.text.labelMedium,
                ),
              ],
            )
          else
            FilledButton.icon(
              onPressed: _busy ? null : _confirm,
              icon: Icon(
                p is ChargeProposal
                    ? Icons.qr_code_2_rounded
                    : Icons.check_rounded,
              ),
              label: Text(
                p is ChargeProposal ? 'Revisar y cobrar' : 'Confirmar meta',
              ),
            ),
        ],
      ),
    );
  }
}
