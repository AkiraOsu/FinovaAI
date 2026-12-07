import 'package:finova_ai/core/config/app_config.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/features/auth/business_setup_page.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Perfil del negocio, datos del usuario, preferencias, seguridad y salida.
class ProfilePage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final config = ref.watch(serverConfigProvider).value;
    final theme = ref.watch(themeModeProvider);
    final business = session.business;
    final user = session.user;
    final c = context.finova;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil'),
        actions: [
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: () => _confirmLogout(context, ref),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.page,
          Space.sm,
          Space.page,
          Space.xxxl,
        ),
        children: [
          FCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const BusinessSetupPage(editing: true),
              ),
            ),
            child: Row(
              children: [
                InitialsAvatar(business?.name ?? 'F', size: 52, dark: true),
                const SizedBox(width: Space.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        business?.name ?? '',
                        style: context.text.titleMedium,
                      ),
                      Text(
                        [
                          if (business?.category != null) business!.category!,
                          if (business?.rfc != null) 'RFC ${business!.rfc}',
                        ].join(' · ').ifEmpty('Agrega giro y RFC'),
                        style: context.text.bodySmall,
                      ),
                      const SizedBox(height: Space.xs),
                      _Tag(
                        label: business?.verificationStatus == 'verified'
                            ? 'Verificado'
                            : 'Sin verificar',
                        positive: business?.verificationStatus == 'verified',
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.muted),
              ],
            ),
          ),
          const SizedBox(height: Space.md),
          _Group(
            title: 'Cuenta',
            children: [
              _InfoRow(
                icon: Icons.person_outline_rounded,
                label: 'Nombre',
                value: user?.fullName ?? '',
              ),
              _InfoRow(
                icon: Icons.mail_outline_rounded,
                label: 'Correo',
                value: user?.email ?? '',
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          _Group(
            title: 'Cobros',
            children: [
              _InfoRow(
                icon: Icons.qr_code_2_rounded,
                label: 'Proveedor',
                value: config?.paymentProvider ?? '…',
              ),
              _InfoRow(
                icon: Icons.timer_outlined,
                label: 'Vigencia del QR',
                value: config == null
                    ? '…'
                    : config.chargeExpirationSeconds == 0
                    ? 'Sin vencimiento'
                    : '${config.chargeExpirationSeconds ~/ 60} min',
              ),
              if (config?.isSimulation ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: Space.sm),
                  child: Text(
                    'El servidor está en modo SIMULACIÓN. Para cobrar de '
                    'verdad se necesita una cuenta de Pey con API key y '
                    'webhook configurados en el backend.',
                    style: context.text.bodySmall,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          _Group(
            title: 'Apariencia',
            children: [
              SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('Sistema'),
                  ),
                  ButtonSegment(value: ThemeMode.light, label: Text('Claro')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro')),
                ],
                selected: {theme},
                onSelectionChanged: (s) =>
                    ref.read(themeModeProvider.notifier).set(s.first),
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          _Group(
            title: 'Seguridad',
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_outline_rounded),
                title: const Text('Cambiar contraseña'),
                subtitle: const Text(
                  'Al cambiarla se cierran tus otras sesiones.',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () async {
                  await ref.read(sessionProvider.notifier).logout();
                  if (context.mounted) context.go(Routes.forgot);
                },
              ),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.verified_user_outlined),
                title: Text('Sesión protegida'),
                subtitle: Text(
                  'Tu sesión se guarda cifrada en el dispositivo y se '
                  'renueva cada 15 minutos.',
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xxl),
          OutlinedButton.icon(
            onPressed: () => _confirmLogout(context, ref),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Cerrar sesión'),
          ),
          const SizedBox(height: Space.lg),
          Center(
            child: Text(
              'FINOVA AI · Servidor ${Uri.parse(AppConfig.apiBaseUrl).host}',
              style: context.text.labelSmall,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Cerrar sesión?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (ok ?? false) await ref.read(sessionProvider.notifier).logout();
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _Group extends StatelessWidget {
  const new({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return FCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: context.text.labelMedium),
          const SizedBox(height: Space.sm),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const new({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.sm),
      child: Row(
        children: [
          Icon(icon, size: 20, color: context.finova.muted),
          const SizedBox(width: Space.md),
          Text(label, style: context.text.bodyMedium),
          const SizedBox(width: Space.md),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: context.text.titleSmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const new({required this.label, required this.positive});

  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: positive ? c.positiveSoft : c.cardAlt,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Text(
        label,
        style: context.text.labelSmall?.copyWith(
          color: positive ? c.positive : c.muted,
        ),
      ),
    );
  }
}
