import 'package:finova_ai/app.dart';
import 'package:finova_ai/core/config/app_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  setUpAll(setUpFonts);

  test('una versión publicada exige una URL https', () {
    for (final bad in ['', '  ', 'http://api.mx', 'api.mx', 'https://']) {
      expect(configProblem(bad, release: true), isNotNull, reason: '"$bad"');
    }
    expect(configProblem('https://api.mx', release: true), isNull);
  });

  test('en desarrollo se permite el servidor local', () {
    expect(configProblem('', release: false), isNull);
    expect(
      resolveBaseUrl('', isWeb: false, platform: TargetPlatform.android),
      'http://10.0.2.2:8080',
    );
    expect(
      resolveBaseUrl('', isWeb: true, platform: TargetPlatform.android),
      'http://localhost:8080',
    );
  });

  test('quita la diagonal final', () {
    expect(
      resolveBaseUrl(
        'https://api.mx/',
        isWeb: true,
        platform: TargetPlatform.windows,
      ),
      'https://api.mx',
    );
  });

  testWidgets('el problema se muestra en pantalla', (tester) async {
    await tester.pumpWidget(ConfigErrorApp(configProblem('', release: true)!));
    expect(find.text('FINOVA AI no puede abrir'), findsOneWidget);
    expect(find.textContaining('API_BASE_URL'), findsOneWidget);
  });
}
