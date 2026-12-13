import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/router.dart';
import 'package:gestia/app/theme.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class GestiaApp extends ConsumerStatefulWidget {
  const GestiaApp({super.key});

  @override
  ConsumerState<GestiaApp> createState() => _GestiaAppState();
}

class _GestiaAppState extends ConsumerState<GestiaApp> {
  late final GoRouter _router = buildRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Gestia',
      debugShowCheckedModeBanner: false,
      theme: GestiaTheme.light(),
      darkTheme: GestiaTheme.dark(),
      routerConfig: _router,
    );
  }
}
