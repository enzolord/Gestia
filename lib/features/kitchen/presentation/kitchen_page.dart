import 'package:gestia/core/ui/module_placeholder.dart';
import 'package:material_ui/material_ui.dart';

class KitchenPage extends StatelessWidget {
  const KitchenPage({super.key});

  @override
  Widget build(BuildContext context) => const ModulePlaceholder(
    icon: Icons.soup_kitchen,
    title: 'Cuisine',
    description: 'Bons de commande en temps réel sur le réseau local.',
  );
}
