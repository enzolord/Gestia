import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/inventory/presentation/inventory_page.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const poulet = StockLevel(
    id: 's1',
    name: 'Poulet',
    unit: StockUnit.kg,
    quantity: 1.5,
    alertThreshold: 2,
    unitCostXaf: 3000,
  );
  const riz = StockLevel(
    id: 's2',
    name: 'Riz',
    unit: StockUnit.kg,
    quantity: 20,
    alertThreshold: 5,
    unitCostXaf: 600,
  );

  Widget page({List<StockLevel> stock = const []}) => ProviderScope(
    overrides: [
      stockLevelsProvider.overrideWith((ref) => Stream.value(stock)),
      recipesProvider.overrideWith(
        (ref) => Stream.value(const [
          MenuRecipe(
            menuItemId: 'm1',
            name: 'Poulet DG',
            priceXaf: 6500,
            ingredients: [
              RecipeIngredient(
                id: 'r1',
                stockItemId: 's1',
                name: 'Poulet',
                unit: StockUnit.kg,
                quantity: 0.25,
                unitCostXaf: 3000,
              ),
            ],
          ),
          MenuRecipe(
            menuItemId: 'm2',
            name: 'Eru',
            priceXaf: 3500,
            ingredients: [],
          ),
        ]),
      ),
      inventoryCountsProvider.overrideWith((ref) => Stream.value(const [])),
    ],
    child: const MaterialApp(home: Scaffold(body: InventoryPage())),
  );

  testWidgets('liste vide : invite à ajouter un ingrédient', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Aucun ingrédient pour le moment.'), findsOneWidget);
    expect(find.text('Ingrédient'), findsOneWidget);
  });

  testWidgets('signale le stock bas en tête de liste', (tester) async {
    await tester.pumpWidget(page(stock: const [riz, poulet]));
    await tester.pumpAndSettle();
    expect(find.text('Stock bas'), findsOneWidget);
    expect(find.text('1,5 kg'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Poulet')).dy,
      lessThan(tester.getTopLeft(find.text('Riz')).dy),
    );
    // Valeur du stock : 1,5 × 3 000 + 20 × 600.
    expect(
      find.textContaining('16 500 FCFA', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('fiches techniques : coût matière et fiche manquante', (
    tester,
  ) async {
    await tester.pumpWidget(page(stock: const [poulet]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fiches techniques'));
    await tester.pumpAndSettle();
    expect(find.text('Coût 750 FCFA · 12 %'), findsOneWidget);
    expect(
      find.text('Aucune fiche technique : la vente ne déduit rien du stock.'),
      findsOneWidget,
    );
  });
}
