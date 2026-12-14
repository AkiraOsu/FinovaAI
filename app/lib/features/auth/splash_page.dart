import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Pantalla de arranque: recupera la sesión guardada. Si el backend no
/// responde, permite reintentar.
class SplashPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(sessionProvider).status;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const FinovaLogo(size: 44),
              const SizedBox(height: Space.xxl),
              if (status == SessionStatus.offline) ...[
                Text(
                  'No pudimos conectar con FINOVA.',
                  style: context.text.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Revisa tu internet. Si funciona, el servidor puede estar '
                  'arrancando: espera un minuto y toca Reintentar. Tu sesión '
                  'sigue guardada.',
                  style: context.text.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: Space.lg),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(sessionProvider.notifier).bootstrap(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(180, 48),
                  ),
                  child: const Text('Reintentar'),
                ),
                const SizedBox(height: Space.sm),
                TextButton(
                  onPressed: () => ref.read(sessionProvider.notifier).logout(),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: const Text('Cerrar sesión'),
                ),
              ] else
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    semanticsLabel: 'Abriendo FINOVA',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
