import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';

void main() {
  test('formatQuantity retire les zéros inutiles', () {
    expect(formatQuantity(1.5, StockUnit.kg), '1,5 kg');
    expect(formatQuantity(2, StockUnit.piece), '2 pce');
    expect(formatQuantity(0.1 + 0.2, StockUnit.l), '0,3 L');
    expect(formatQuantity(-0.25, StockUnit.kg), '-0,25 kg');
  });

  test('roundQuantity supprime le bruit des flottants', () {
    expect(roundQuantity(0.1 + 0.2 - 0.3), 0);
    expect(roundQuantity(1.0004), 1);
  });

  test('taux de coulage sans vente valorisée : indéfini', () {
    final report = InventoryReport(
      countId: 'c',
      countedAt: DateTime.utc(2026),
      lines: const [
        VarianceLine(
          stockItemId: 's',
          name: 'Sel',
          unit: StockUnit.kg,
          purchased: 1,
          sold: 0,
          wasted: 0,
          expected: 1,
          counted: 1.2,
          unitCostXaf: 500,
        ),
      ],
    );
    expect(report.shrinkageRate, isNull);
    expect(report.shrinkageValueXaf, 0);
    expect(report.netVarianceValueXaf, 100);
  });

  test('fiche technique sans prix : pas de taux de coût matière', () {
    const recipe = MenuRecipe(
      menuItemId: 'm',
      name: 'Eau offerte',
      priceXaf: 0,
      ingredients: [],
    );
    expect(recipe.foodCostRate, isNull);
    expect(recipe.costXaf, 0);
  });
}
