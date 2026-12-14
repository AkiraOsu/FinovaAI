import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/auth/auth_widgets.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Recuperación de contraseña en dos pasos: solicitar código y definir una
/// contraseña nueva con ese código.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const new({super.key, this.accountEmail});

  /// Correo de la sesión abierta cuando se llega desde Perfil. La sesión se
  /// cierra solo si la contraseña de verdad cambió.
  final String? accountEmail;

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordState();
}

class _ForgotPasswordState extends ConsumerState<ForgotPasswordPage> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.accountEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _codeStep = false;

  /// El servidor no puede enviar correos: no hay código que pedir.
  bool _unavailable = false;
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
      if (!mounted) return;
      setState(() {
        if (!r.canDeliver && r.devToken == null) {
          _unavailable = true;
          _notice =
              'La recuperación por correo todavía no está disponible en '
              'FINOVA, así que no se envió ningún mensaje. Si recuerdas tu '
              'contraseña, entra con ella. Si no, por ahora no podemos '
              'cambiarla desde la app.';
          return;
        }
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
      if (widget.accountEmail != null) {
        // El backend ya cerró todas las sesiones de la cuenta.
        await ref.read(sessionProvider.notifier).logout();
      } else {
        _leave();
      }
    } on Exception catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _leave() => Navigator.of(context).canPop()
      ? Navigator.of(context).pop()
      : context.go(Routes.login);

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: widget.accountEmail == null
          ? 'Recupera tu acceso'
          : 'Cambia tu contraseña',
      subtitle: _codeStep
          ? 'Escribe el código que recibiste y tu nueva contraseña.'
          : 'Pide un código para crear una contraseña nueva.',
      action: _unavailable
          ? FilledButton(onPressed: _leave, child: const Text('Volver'))
          : BusyButton(
              label: _codeStep ? 'Guardar contraseña' : 'Pedir código',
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
                enabled:
                    !_codeStep && !_unavailable && widget.accountEmail == null,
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
          NoticeBox(_notice!),
        ],
      ],
    );
  }
}
