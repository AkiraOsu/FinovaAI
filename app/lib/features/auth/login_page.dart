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

class LoginPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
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
          .login(_email.text.trim(), _password.text);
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
      title: 'Bienvenido de vuelta',
      subtitle: 'Entra para cobrar y ver cómo va tu negocio.',
      action: BusyButton(label: 'Entrar', busy: _busy, onPressed: _submit),
      footer: Column(
        children: [
          TextButton(
            onPressed: () => context.pushReplacement(Routes.register),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('¿No tienes cuenta? Crea una'),
          ),
          const PrivacyLink(),
        ],
      ),
      children: [
        if (ref.watch(sessionProvider).expired) ...[
          const NoticeBox(
            'Tu sesión terminó. Entra otra vez para seguir. Tus cobros y '
            'ventas siguen guardados.',
            icon: Icons.lock_clock_outlined,
          ),
          const SizedBox(height: Space.lg),
        ],
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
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
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Escribe tu contraseña' : null,
                  onSubmitted: (_) => _submit(),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => context.push(Routes.forgot),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Text('¿Olvidaste tu contraseña?'),
          ),
        ),
      ],
    );
  }
}
