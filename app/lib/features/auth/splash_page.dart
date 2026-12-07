import 'package:finova_ai/core/config/app_config.dart';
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
        child: Padding(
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
                ),
                const SizedBox(height: Space.xs),
                Text(
                  'Servidor: ${AppConfig.apiBaseUrl}',
                  style: context.text.bodySmall,
                ),
                const SizedBox(height: Space.lg),
                OutlinedButton(
                  onPressed: () =>
                      ref.read(sessionProvider.notifier).bootstrap(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(180, 46),
                  ),
                  child: const Text('Reintentar'),
                ),
              ] else
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
