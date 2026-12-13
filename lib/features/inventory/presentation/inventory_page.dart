import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/inventory/presentation/counts_tab.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:gestia/features/inventory/presentation/recipes_tab.dart';
import 'package:gestia/features/inventory/presentation/stock_tab.dart';
import 'package:material_ui/material_ui.dart';

/// Module stocks : niveaux et alertes, fiches techniques, inventaires et
/// rapport d'écarts (coulage).
class InventoryPage extends ConsumerWidget {
  const InventoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = ref.watch(restockAlertCountProvider);
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(
                child: Badge(
                  isLabelVisible: alerts > 0,
                  label: Text('$alerts'),
                  offset: const Offset(14, -6),
                  child: const Text('Stock'),
                ),
              ),
              const Tab(text: 'Fiches techniques'),
              const Tab(text: 'Inventaires'),
            ],
          ),
          const Expanded(
            child: TabBarView(
              children: [StockTab(), RecipesTab(), CountsTab()],
            ),
          ),
        ],
      ),
    );
  }
}
