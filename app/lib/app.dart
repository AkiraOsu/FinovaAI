import 'package:finova_ai/design/app_frame.dart';
import 'package:finova_ai/design/theme.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class FinovaApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'FINOVA AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (_, child) => AppFrame(
        slow: ref.watch(slowServerProvider),
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}

/// La compilación no tiene una dirección de servidor válida: se dice aquí en
/// vez de abrir una app que fallaría como si no hubiera internet.
class ConfigErrorApp extends StatelessWidget {
  const new(this.problem, {super.key});

  final String problem;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FINOVA AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.xxl),
              child: Column(
                children: [
                  Icon(
                    Icons.report_gmailerrorred_rounded,
                    size: 48,
                    color: context.finova.dangerText,
                  ),
                  const SizedBox(height: Space.lg),
                  Text(
                    'FINOVA AI no puede abrir',
                    style: context.text.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    '$problem Avisa a quien te compartió la app.',
                    style: context.text.bodyLarge,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
