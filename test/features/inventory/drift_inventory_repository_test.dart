import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/inventory/data/drift_inventory_repository.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftInventoryRepository stock;
  late DriftPosRepository pos;
  late PosMenu menu;

  String menuId(String name) => menu.items.firstWhere((i) => i.name == name).id;

  Future<StockLevel> level(String id) async =>
      (await stock.watchStock().first).firstWhere((s) => s.id == id);

  void tick() => clock.current = clock.current.add(const Duration(minutes: 1));

  Future<void> sell(String name, int quantity) async {
    final orderId = await pos.openOrder(type: OrderType.takeaway);
    for (var i = 0; i < quantity; i++) {
      await pos.addItem(orderId, menuId(name));
    }
    await pos.payCash(orderId, receivedXaf: 1000000);
    tick();
  }

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 8));
    const ids = UuidV7Generator();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    ).seedIfEmpty();
    stock = DriftInventoryRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    menu = await pos.watchMenu().first;
  });

  tearDown(() => db.close());

  group('ingrédients', () {
    test('crée, modifie et refuse les doublons', () async {
      final id = await stock.createItem(
        name: ' Poulet ',
        unit: StockUnit.kg,
        alertThreshold: 2,
        unitCostXaf: 2500,
      );
      expect((await level(id)).name, 'Poulet');
      await expectLater(
        stock.createItem(name: 'poulet', unit: StockUnit.kg),
        throwsA(isA<InventoryException>()),
      );
      await stock.updateItem(
        id,
        name: 'Poulet fermier',
        alertThreshold: 3,
        unitCostXaf: 3000,
      );
      final updated = await level(id);
      expect(updated.name, 'Poulet fermier');
      expect(updated.unitCostXaf, 3000);
    });

    test('rejette les valeurs invalides', () async {
      await expectLater(
        stock.createItem(name: '  ', unit: StockUnit.g),
        throwsA(isA<InventoryException>()),
      );
      await expectLater(
        stock.createItem(name: 'Sel', unit: StockUnit.g, alertThreshold: -1),
        throwsA(isA<InventoryException>()),
      );
    });

    test('niveau = somme des mouvements, statut et alerte', () async {
      final id = await stock.createItem(
        name: 'Huile',
        unit: StockUnit.l,
        alertThreshold: 2,
      );
      expect((await level(id)).status, StockStatus.out);
      await stock.recordPurchase(id, 5, unitCostXaf: 1200, note: 'Marché');
      expect((await level(id)).quantity, 5);
      expect((await level(id)).unitCostXaf, 1200);
      expect((await level(id)).status, StockStatus.ok);
      await stock.recordWaste(id, 3.5, note: 'renversée');
      final after = await level(id);
      expect(after.quantity, 1.5);
      expect(after.status, StockStatus.low);
      expect(after.needsRestock, isTrue);
      await expectLater(
        stock.recordWaste(id, 0),
        throwsA(isA<InventoryException>()),
      );
    });

    test('chaque écriture est inscrite au journal de synchro', () async {
      final id = await stock.createItem(name: 'Riz', unit: StockUnit.kg);
      await stock.recordPurchase(id, 10);
      final tables = (await db.select(db.syncOutbox).get()).map(
        (e) => e.entityTable,
      );
      expect(tables, containsAll(['stock_items', 'stock_movements']));
    });

    test('archiver retire l’ingrédient des listes et des fiches', () async {
      final id = await stock.createItem(name: 'Crevettes', unit: StockUnit.kg);
      await stock.setRecipeIngredient(
        menuItemId: menuId('Ndolé crevettes'),
        stockItemId: id,
        quantity: 0.1,
      );
      await stock.archiveItem(id);
      expect(await stock.watchStock().first, isEmpty);
      final recipe = (await stock.watchRecipes().first).firstWhere(
        (r) => r.name == 'Ndolé crevettes',
      );
      expect(recipe.ingredients, isEmpty);
    });
  });

  group('fiches techniques', () {
    test(
      'ajoute, remplace et retire un ingrédient ; calcule le coût',
      () async {
        final poulet = await stock.createItem(
          name: 'Poulet',
          unit: StockUnit.kg,
          unitCostXaf: 3000,
        );
        final plantain = await stock.createItem(
          name: 'Plantain',
          unit: StockUnit.piece,
          unitCostXaf: 100,
        );
        final dg = menuId('Poulet DG');
        await stock.setRecipeIngredient(
          menuItemId: dg,
          stockItemId: poulet,
          quantity: 0.25,
        );
        await stock.setRecipeIngredient(
          menuItemId: dg,
          stockItemId: plantain,
          quantity: 2,
        );
        await stock.setRecipeIngredient(
          menuItemId: dg,
          stockItemId: poulet,
          quantity: 0.3,
        );
        var recipe = (await stock.watchRecipes().first).firstWhere(
          (r) => r.menuItemId == dg,
        );
        expect(recipe.ingredients, hasLength(2));
        expect(recipe.costXaf, 900 + 200);
        expect(recipe.foodCostRate, closeTo(1100 / 6500, 1e-9));

        await stock.removeRecipeIngredient(
          recipe.ingredients.firstWhere((i) => i.name == 'Plantain').id,
        );
        recipe = (await stock.watchRecipes().first).firstWhere(
          (r) => r.menuItemId == dg,
        );
        expect(recipe.ingredients.single.name, 'Poulet');
      },
    );
  });

  group('déduction automatique des ventes', () {
    test('un ticket encaissé déduit fiche technique × quantité', () async {
      final poulet = await stock.createItem(name: 'Poulet', unit: StockUnit.kg);
      await stock.recordPurchase(poulet, 10);
      await stock.setRecipeIngredient(
        menuItemId: menuId('Poulet DG'),
        stockItemId: poulet,
        quantity: 0.25,
      );
      await sell('Poulet DG', 3);
      expect((await level(poulet)).quantity, 9.25);

      final sales = await (db.select(
        db.stockMovements,
      )..where((m) => m.reason.equals('sale'))).get();
      expect(sales.single.orderId, isNotNull);
    });

    test('un article sans fiche technique ne déduit rien', () async {
      final poulet = await stock.createItem(name: 'Poulet', unit: StockUnit.kg);
      await stock.recordPurchase(poulet, 10);
      await sell('Eru', 2);
      expect((await level(poulet)).quantity, 10);
    });

    test('un ticket annulé ne déduit rien', () async {
      final poulet = await stock.createItem(name: 'Poulet', unit: StockUnit.kg);
      await stock.recordPurchase(poulet, 10);
      await stock.setRecipeIngredient(
        menuItemId: menuId('Poulet DG'),
        stockItemId: poulet,
        quantity: 0.25,
      );
      final orderId = await pos.openOrder(type: OrderType.takeaway);
      await pos.addItem(orderId, menuId('Poulet DG'));
      await pos.cancel(orderId);
      expect((await level(poulet)).quantity, 10);
    });
  });

  group('inventaire et écarts', () {
    test(
      'compare théorique et réel, corrige le stock et chiffre le coulage',
      () async {
        final poulet = await stock.createItem(
          name: 'Poulet',
          unit: StockUnit.kg,
          unitCostXaf: 3000,
        );
        final huile = await stock.createItem(
          name: 'Huile',
          unit: StockUnit.l,
          unitCostXaf: 1500,
        );
        await stock.recordPurchase(poulet, 10);
        await stock.recordPurchase(huile, 4);
        await stock.setRecipeIngredient(
          menuItemId: menuId('Poulet DG'),
          stockItemId: poulet,
          quantity: 0.25,
        );
        tick();
        await sell('Poulet DG', 8); // 2 kg consommés en théorie.
        await stock.recordWaste(poulet, 0.5, note: 'périmé');
        tick();

        // Théorique : 10 - 2 - 0,5 = 7,5 kg ; compté 7 kg -> 0,5 kg de coulage.
        final countId = await stock.recordCount({
          poulet: 7,
          huile: 4,
        }, note: 'Fin de semaine');
        expect((await level(poulet)).quantity, 7);

        final report = await stock.report(countId);
        expect(report.periodStart, isNull);
        expect(report.note, 'Fin de semaine');
        final p = report.lines.firstWhere((l) => l.name == 'Poulet');
        expect(p.purchased, 10);
        expect(p.sold, 2);
        expect(p.wasted, 0.5);
        expect(p.expected, 7.5);
        expect(p.counted, 7);
        expect(p.variance, -0.5);
        expect(p.varianceValueXaf, -1500);
        expect(report.lines.firstWhere((l) => l.name == 'Huile').variance, 0);
        expect(report.shrinkageValueXaf, 1500);
        expect(report.soldValueXaf, 6000);
        expect(report.shrinkageRate, closeTo(0.25, 1e-9));

        final summaries = await stock.watchCounts().first;
        expect(summaries.single.itemCount, 2);
        expect(summaries.single.varianceValueXaf, -1500);
      },
    );

    test('le rapport suivant ne couvre que la période écoulée', () async {
      final poulet = await stock.createItem(name: 'Poulet', unit: StockUnit.kg);
      await stock.recordPurchase(poulet, 10);
      tick();
      await stock.recordCount({poulet: 9});
      tick();
      await stock.recordPurchase(poulet, 5);
      tick();
      final second = await stock.recordCount({poulet: 14});
      final report = await stock.report(second);
      expect(report.periodStart, isNotNull);
      final line = report.lines.single;
      expect(line.purchased, 5);
      expect(line.expected, 14);
      expect(line.variance, 0);
    });

    test('refuse un inventaire vide ou négatif', () async {
      final poulet = await stock.createItem(name: 'Poulet', unit: StockUnit.kg);
      await expectLater(
        stock.recordCount({}),
        throwsA(isA<InventoryException>()),
      );
      await expectLater(
        stock.recordCount({poulet: -1}),
        throwsA(isA<InventoryException>()),
      );
      expect(await stock.watchCounts().first, isEmpty);
    });
  });
}
