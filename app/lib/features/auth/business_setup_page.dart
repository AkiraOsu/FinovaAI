import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/auth/auth_widgets.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const businessCategories = [
  'Cafetería',
  'Restaurante',
  'Tienda de abarrotes',
  'Panadería',
  'Servicios profesionales',
  'Taller',
  'Belleza y estética',
  'Otro',
];

/// Configuración inicial (y edición) de los datos del negocio.
class BusinessSetupPage extends ConsumerStatefulWidget {
  const new({super.key, this.editing = false});

  final bool editing;

  @override
  ConsumerState<BusinessSetupPage> createState() => _BusinessSetupState();
}

class _BusinessSetupState extends ConsumerState<BusinessSetupPage> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _rfc;
  String? _category;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final b = ref.read(sessionProvider).business;
    _name = TextEditingController(text: b?.name);
    _rfc = TextEditingController(text: b?.rfc);
    _category = b?.category;
  }

  @override
  void dispose() {
    _name.dispose();
    _rfc.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .saveBusiness(
            name: _name.text.trim(),
            category: _category,
            rfc: _rfc.text.trim().isEmpty ? null : _rfc.text.trim(),
          );
      if (widget.editing && mounted) Navigator.of(context).pop();
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).user;
    return AuthScaffold(
      showBack: widget.editing,
      title: widget.editing
          ? 'Datos del negocio'
          : 'Hola${user == null ? '' : ', ${user.firstName}'}',
      subtitle: widget.editing
          ? 'Actualiza la información que aparece en tus cobros.'
          : 'Cuéntanos de tu negocio para empezar a cobrar.',
      action: BusyButton(
        label: widget.editing ? 'Guardar' : 'Continuar',
        busy: _busy,
        onPressed: _submit,
      ),
      footer: widget.editing
          ? null
          : TextButton(
              onPressed: () => ref.read(sessionProvider.notifier).logout(),
              child: const Text('Salir'),
            ),
      children: [
        Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre del negocio',
                ),
                validator: (v) =>
                    Validators.required(v, 'Escribe el nombre del negocio'),
              ),
              const SizedBox(height: Space.lg),
              Text('Giro', style: context.text.titleSmall),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final cat in businessCategories)
                    ChoiceChip(
                      label: Text(cat),
                      selected: _category == cat,
                      onSelected: (_) => setState(() => _category = cat),
                    ),
                ],
              ),
              const SizedBox(height: Space.lg),
              TextFormField(
                controller: _rfc,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'RFC (opcional)'),
                validator: Validators.rfc,
              ),
              const SizedBox(height: Space.sm),
              Text(
                'FINOVA no verifica el RFC con el SAT todavía. La '
                'verificación de identidad se habilitará con el proveedor '
                'de pagos.',
                style: context.text.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
