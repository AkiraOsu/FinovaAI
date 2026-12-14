import 'package:finova_ai/core/utils/formatters.dart';
import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Comprobante de un cobro: concepto, referencia, fechas, id de operación y
/// pagos recibidos.
class ReceiptCard extends StatelessWidget {
  const new({required this.charge, super.key});

  final Charge charge;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    final rows = <(String, String, bool)>[
      ('Concepto', charge.displayConcept, false),
      ('Estado', charge.statusLabel, false),
      if (charge.reasonLabel != null) ('Detalle', charge.reasonLabel!, false),
      ('Referencia', charge.reference, false),
      ('Creado', formatDateTime(charge.createdAt), false),
      if (charge.receivedCents > 0 &&
          charge.receivedCents != charge.amountCents) ...[
        ('Monto del cobro', formatMxn(charge.amountCents), false),
        ('Dinero recibido', formatMxn(charge.receivedCents), false),
      ],
      if (charge.paidAt != null)
        ('Pagado', formatDateTime(charge.paidAt!), false),
      (
        'Medio',
        charge.isSimulated ? 'Simulación (sin dinero real)' : 'CoDi vía Pey',
        false,
      ),
      ('ID de operación', charge.id, true),
      for (final p in charge.payments)
        (
          p.isSimulated ? 'Transacción simulada' : 'Transacción Pey',
          p.providerTransactionId,
          true,
        ),
    ];
    return FCard(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.sm,
      ),
      child: Column(
        children: [
          for (final (i, (label, value, copyable)) in rows.indexed) ...[
            if (i > 0) const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(label, style: context.text.bodySmall),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.right,
                      style: copyable
                          ? context.text.labelMedium?.copyWith(color: c.text)
                          : context.text.titleSmall,
                    ),
                  ),
                  if (copyable)
                    IconButton(
                      tooltip: 'Copiar $label',
                      iconSize: 16,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: value));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$label copiado')),
                          );
                        }
                      },
                      icon: const Icon(Icons.copy_rounded),
                    ),
                ],
              ),
            ),
          ],
          for (final p in charge.payments)
            if (p.flags.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.md),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: c.warningText,
                    ),
                    const SizedBox(width: Space.sm),
                    Expanded(
                      child: Text(
                        'Pago de ${formatMxn(p.amountCents)}: '
                        '${p.flags.map(_flagLabel).join(', ')}',
                        style: context.text.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}

String _flagLabel(String f) => switch (f) {
  'amount_mismatch' => 'monto distinto al cobro',
  'paid_after_cancel' => 'llegó después de cancelar',
  'extra_payment' => 'pago adicional al mismo QR',
  _ => 'pago con aviso del banco',
};
