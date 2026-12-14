import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/edition.dart';
import 'package:material_ui/material_ui.dart';

/// Point d'entrée de Gestia Hôtel, application séparée du restaurant.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(
      overrides: [editionProvider.overrideWithValue(GestiaEdition.hotel)],
      child: const GestiaApp(),
    ),
  );
}
