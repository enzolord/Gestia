import 'package:gestia/core/ui/empty_state.dart';
import 'package:material_ui/material_ui.dart';

/// Écran provisoire d'un module de la V1, en attendant son implémentation.
class ModulePlaceholder extends StatelessWidget {
  const ModulePlaceholder({
    required this.icon,
    required this.title,
    required this.description,
    super.key,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: icon,
    title: title,
    message: description,
    badge: 'Bientôt disponible',
  );
}
