import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/router.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/features/staff/presentation/staff_gate.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class GestiaApp extends ConsumerStatefulWidget {
  const GestiaApp({super.key});

  @override
  ConsumerState<GestiaApp> createState() => _GestiaAppState();
}

class _GestiaAppState extends ConsumerState<GestiaApp> {
  late final GestiaEdition _edition = ref.read(editionProvider);
  late final GoRouter _router = buildRouter(_edition);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: _edition.displayName,
      debugShowCheckedModeBanner: false,
      theme: GestiaTheme.light(),
      darkTheme: GestiaTheme.dark(),
      routerConfig: _router,
      builder: (context, child) => StaffGate(child: child ?? const SizedBox()),
    );
  }
}
