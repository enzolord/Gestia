import 'package:gestia/core/ui/module_placeholder.dart';
import 'package:material_ui/material_ui.dart';

class InventoryPage extends StatelessWidget {
  const InventoryPage({super.key});

  @override
  Widget build(BuildContext context) => const ModulePlaceholder(
    icon: Icons.inventory_2,
    title: 'Stocks',
    description: 'Ingrédients, fiches techniques, alertes de rupture.',
  );
}
