import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: GestiaApp()));
}
