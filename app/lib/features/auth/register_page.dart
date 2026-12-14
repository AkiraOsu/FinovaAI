import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/auth/auth_widgets.dart';
import 'package:finova_ai/features/legal/privacy_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(sessionProvider.notifier)
          .register(_name.text.trim(), _email.text.trim(), _password.text);
      TextInput.finishAutofillContext();
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Crea tu cuenta',
      subtitle: 'Registra tu negocio para generar cobros con QR.',
      action: BusyButton(
        label: 'Crear cuenta',
        busy: _busy,
        onPressed: _submit,
      ),
      footer: Column(
        children: [
          TextButton(
            onPressed: () => context.pushReplacement(Routes.login),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('¿Ya tienes cuenta? Inicia sesión'),
          ),
          Text(
            'Antes de crear tu cuenta, lee cómo usamos tus datos.',
            textAlign: TextAlign.center,
            style: context.text.bodySmall,
          ),
          const PrivacyLink(),
        ],
      ),
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Tu nombre'),
                  validator: (v) => Validators.required(v, 'Escribe tu nombre'),
                ),
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Correo electrónico',
                  ),
                  validator: Validators.email,
                ),
                const SizedBox(height: Space.md),
                PasswordField(
                  controller: _password,
                  autofillHints: const [AutofillHints.newPassword],
                  validator: Validators.newPassword,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: Space.sm),
                Text(
                  'Mínimo 8 caracteres, con letras y números.',
                  style: context.text.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
