import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/auth/auth_widgets.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Recuperación de contraseña en dos pasos: solicitar código y definir una
/// contraseña nueva con ese código.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordState();
}

class _ForgotPasswordState extends ConsumerState<ForgotPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _codeStep = false;
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(authRepositoryProvider)
          .forgotPassword(_email.text.trim());
      setState(() {
        _codeStep = true;
        _notice = r.message;
        // Solo en desarrollo: el backend no tiene proveedor de correo y
        // devuelve el código para poder probar el flujo.
        if (r.devToken != null) {
          _code.text = r.devToken!;
          _notice =
              '${r.message}\n\nModo desarrollo: el envío de correos no '
              'está configurado, así que el código se llenó automáticamente.';
        }
      });
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(authRepositoryProvider)
          .resetPassword(_code.text.trim(), _password.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contraseña actualizada. Inicia sesión.')),
      );
      context.pop();
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Recupera tu acceso',
      subtitle: _codeStep
          ? 'Escribe el código que recibiste y tu nueva contraseña.'
          : 'Te enviaremos instrucciones a tu correo.',
      action: BusyButton(
        label: _codeStep ? 'Guardar contraseña' : 'Enviar instrucciones',
        busy: _busy,
        onPressed: _codeStep ? _reset : _request,
      ),
      children: [
        Form(
          key: _form,
          child: Column(
            children: [
              TextFormField(
                controller: _email,
                enabled: !_codeStep,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico',
                ),
                validator: Validators.email,
              ),
              if (_codeStep) ...[
                const SizedBox(height: Space.md),
                TextFormField(
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'Código'),
                  validator: (v) => v == null || v.trim().length < 10
                      ? 'Código inválido'
                      : null,
                ),
                const SizedBox(height: Space.md),
                PasswordField(
                  controller: _password,
                  label: 'Nueva contraseña',
                  autofillHints: const [AutofillHints.newPassword],
                  validator: Validators.newPassword,
                ),
              ],
            ],
          ),
        ),
        if (_notice != null) ...[
          const SizedBox(height: Space.lg),
          FCard(
            color: context.finova.cardAlt,
            child: Text(_notice!, style: context.text.bodyMedium),
          ),
        ],
      ],
    );
  }
}
