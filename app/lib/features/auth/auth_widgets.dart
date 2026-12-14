import 'package:finova_ai/design/tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Estructura común de las pantallas de acceso: botón atrás, título,
/// subtítulo, formulario desplazable y acción principal abajo.
class AuthScaffold extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.children,
    required this.action,
    super.key,
    this.showBack = true,
    this.footer,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget action;
  final bool showBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    // Con letra grande o pantalla baja, el botón va dentro del contenido: fijo
    // abajo taparía el formulario.
    final media = MediaQuery.of(context);
    final tight =
        media.size.height - media.viewInsets.vertical < 480 ||
        media.textScaler.scale(10) > 15;
    final actions = Column(
      children: [
        action,
        if (footer != null) ...[const SizedBox(height: Space.md), footer!],
      ],
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: showBack,
        leading: showBack && Navigator.of(context).canPop()
            ? IconButton(
                tooltip: 'Atrás',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: Space.xxl),
                children: [
                  Text(title, style: context.text.headlineMedium),
                  const SizedBox(height: Space.sm),
                  Text(
                    subtitle,
                    style: context.text.bodyLarge?.copyWith(
                      color: context.finova.muted,
                    ),
                  ),
                  const SizedBox(height: Space.xxl),
                  ...children,
                  if (tight) ...[
                    const SizedBox(height: Space.xl),
                    actions,
                    const SizedBox(height: Space.lg),
                  ],
                ],
              ),
            ),
            if (!tight)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.xxl,
                  Space.sm,
                  Space.xxl,
                  Space.lg,
                ),
                child: actions,
              ),
          ],
        ),
      ),
    );
  }
}

/// Botón principal con indicador de carga.
class BusyButton extends StatelessWidget {
  const new({
    required this.label,
    required this.busy,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: busy ? null : onPressed,
      child: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                semanticsLabel: 'Espera un momento',
              ),
            )
          : Text(label),
    );
  }
}

/// Campo de contraseña con botón para mostrarla.
class PasswordField extends StatefulWidget {
  const new({
    required this.controller,
    super.key,
    this.label = 'Contraseña',
    this.validator,
    this.autofillHints = const [AutofillHints.password],
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final FormFieldValidator<String>? validator;
  final Iterable<String> autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscure,
      autofillHints: widget.autofillHints,
      validator: widget.validator,
      onFieldSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          tooltip: _obscure ? 'Mostrar contraseña' : 'Ocultar contraseña',
          icon: Icon(
            _obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    );
  }
}

/// Validaciones de formulario (el backend repite estas reglas).
abstract final class Validators {
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static String? email(String? v) {
    if (v == null || v.trim().isEmpty) return 'Escribe tu correo';
    if (!_email.hasMatch(v.trim())) return 'Correo inválido';
    return null;
  }

  static String? newPassword(String? v) {
    if (v == null || v.length < 8) return 'Mínimo 8 caracteres';
    if (!RegExp('[A-Za-z]').hasMatch(v)) return 'Incluye al menos una letra';
    if (!RegExp('[0-9]').hasMatch(v)) return 'Incluye al menos un número';
    return null;
  }

  static String? required(String? v, String message) =>
      v == null || v.trim().length < 2 ? message : null;

  static final _rfc = RegExp(r'^([A-ZÑ&]{3,4})\d{6}([A-Z\d]{3})$');

  static String? rfc(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    return _rfc.hasMatch(v.trim().toUpperCase()) ? null : 'RFC inválido';
  }
}
