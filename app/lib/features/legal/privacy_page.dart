// Cada elemento de la lista es un párrafo partido en varias líneas.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:finova_ai/core/config/responsible.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Aviso de privacidad. Describe lo que el código guarda y envía: tablas de
/// `backend/src/db/migrations.ts`, `pey.provider.ts` y `assistant.service.ts`.
/// Si alguno cambia, este texto cambia.
class PrivacyPage extends StatelessWidget {
  const new({super.key});

  static const _sections = <(String, List<String>)>[
    (
      'Qué datos guardamos',
      [
        'Tu cuenta: nombre, correo y contraseña. La contraseña se guarda '
            'transformada con un cálculo que no se puede revertir: nadie puede '
            'leerla.',
        'Tu negocio: nombre, giro y RFC. El giro y el RFC son opcionales.',
        'Tus cobros: monto, concepto, referencia, fecha, estado y los pagos '
            'que Pey confirma, con su número de transacción y el aviso de '
            'pago que manda Pey.',
        'Tus metas de ventas y una bitácora de lo que haces con cobros y '
            'metas.',
        'Códigos de sesión para que no tengas que entrar cada vez.',
        'No pedimos ni guardamos datos bancarios de tus clientes. Lo que '
            'escribes en “Concepto” sí se guarda: no pongas ahí datos '
            'personales de tu cliente.',
      ],
    ),
    (
      'Para qué los usamos',
      [
        'Para darte acceso, generar tus cobros, registrar los pagos y '
            'mostrarte tus ventas, metas y estadísticas.',
        'No vendemos tus datos ni los usamos para publicidad.',
      ],
    ),
    (
      'A quién se envían',
      [
        'Pey, solo cuando los cobros reales están activos: recibe el monto, '
            'el concepto, la referencia y el identificador de cada cobro para '
            'generar el QR CoDi. En modo simulación no se le envía nada.',
        'Render: es la empresa donde están el servidor y la base de datos de '
            'FINOVA. Ahí se guarda todo lo anterior. El servidor también '
            'registra la dirección IP desde la que te conectas.',
        'Anthropic, solo cuando el asistente consulta a Claude: recibe tu '
            'pregunta, los últimos mensajes de esa conversación y los datos de '
            'ventas, cobros y metas que hacen falta para contestar. Si Claude '
            'no está activado en el servidor, no se le envía nada.',
        'Google: la app descarga de sus servidores la letra que usa y, en la '
            'versión web, el programa que dibuja la pantalla. Google recibe tu '
            'dirección IP, no tus datos de FINOVA.',
      ],
    ),
    (
      'Qué queda en tu teléfono o navegador',
      [
        'Un código de sesión cifrado y tu preferencia de tema claro u oscuro. '
            'El código se borra al cerrar sesión.',
        'La conversación con el asistente no se guarda: desaparece al cerrar '
            'la app.',
      ],
    ),
    (
      'Cómo pedir ver, corregir o borrar tus datos',
      [
        'El nombre, giro y RFC de tu negocio los corriges en Perfil. Para ver, '
            'corregir o borrar lo demás, o para pedir que dejemos de usar tus '
            'datos, escribe a la persona responsable desde el correo de tu '
            'cuenta. La app todavía no tiene un botón para borrar la cuenta.',
        'Pey, Render y Anthropic tienen sus propios avisos de privacidad.',
      ],
    ),
    (
      'Cambios a este aviso',
      ['Si cambia lo que guardamos o enviamos, actualizaremos esta página.'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aviso de privacidad'),
        leading: const BackOrHomeButton(),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Space.page,
            Space.sm,
            Space.page,
            Space.xxxl,
          ),
          children: [
            Text(
              'Este aviso explica qué datos tuyos usa FINOVA AI, para qué y '
              'con quién se comparten.',
              style: context.text.bodyLarge,
            ),
            const SizedBox(height: Space.xl),
            const _Responsible(),
            for (final (title, lines) in _sections) ...[
              const SizedBox(height: Space.xl),
              Semantics(
                header: true,
                child: Text(title, style: context.text.titleLarge),
              ),
              for (final line in lines) ...[
                const SizedBox(height: Space.sm),
                Text(
                  line,
                  style: context.text.bodyLarge?.copyWith(height: 1.45),
                ),
              ],
            ],
            const SizedBox(height: Space.xxl),
            Text(
              'Última actualización: ${Responsible.updated}',
              style: context.text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _Responsible extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Quién es responsable de tus datos',
              style: context.text.titleLarge,
            ),
          ),
          const SizedBox(height: Space.sm),
          for (final (label, value) in const [
            ('Nombre', Responsible.name),
            ('Correo', Responsible.email),
            ('Domicilio', Responsible.address),
          ])
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: SelectableText(
                '$label: $value',
                style: context.text.bodyLarge?.copyWith(
                  color: value == Responsible.pending
                      ? context.finova.dangerText
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Enlace al aviso para las pantallas de acceso.
class PrivacyLink extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => context.push(Routes.privacy),
    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    child: const Text('Aviso de privacidad'),
  );
}
