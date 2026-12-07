import 'dart:async';
import 'dart:developer';

import 'package:finova_ai/app.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

/// Arranca la app. Los tres sabores (development, staging, production)
/// comparten este código. La URL del backend llega con
/// `--dart-define=API_BASE_URL=...`.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    log(details.exceptionAsString(), stackTrace: details.stack);
  };
  await initializeDateFormatting('es_MX');
  runApp(const ProviderScope(child: FinovaApp()));
}
