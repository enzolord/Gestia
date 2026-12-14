import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/inventory/data/drift_inventory_repository.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/menu/data/drift_menu_repository.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftMenuRepository menu;
  late String owner;
  late String cashier;
  late String waiter;
  const ids = UuidV7Generator();

  Future<MenuCatalog> catalog() => menu.watchCatalog().first;

  Future<List<AuditEntryRow>> audit(AuditAction action) => (db.select(
    db.auditEntries,
  )..where((a) => a.action.equals(action.name))).get();

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 14, 9));
    menu = DriftMenuRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    final staff = StaffDirectory(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    owner = (await staff.createOwner('Mme Ngo')).id;
    cashier = (await staff.createMember('Awa', StaffRole.cashier)).id;
    waiter = (await staff.createMember('Paul', StaffRole.waiter)).id;
  });

  tearDown(() => db.close());

  Future<String> plats() => menu.createCategory('Plats', staffId: owner);

  test('réserve la carte aux responsables', () async {
    await expectLater(
      menu.createCategory('Plats', staffId: cashier),
      throwsA(
        isA<MenuException>().having(
          (e) => e.message,
          'message',
          contains('Propriétaire'),
        ),
      ),
    );
    final category = await plats();
    final id = await menu.saveItem(
      MenuItemDraft(categoryId: category, name: 'Eru', priceXaf: 3500),
      staffId: owner,
    );
    // La caisse peut signaler une rupture, pas un serveur.
    await menu.setItemAvailability(id, available: false, staffId: cashier);
    expect((await catalog()).item(id)!.isAvailable, isFalse);
    await expectLater(
      menu.setItemAvailability(id, available: true, staffId: waiter),
      throwsA(isA<MenuException>()),
    );
  });

  test('crée catégories et articles, synchronisés, sans doublon', () async {
    final category = await plats();
    await expectLater(
      menu.createCategory(' plats ', staffId: owner),
      throwsA(isA<MenuException>()),
    );
    final id = await menu.saveItem(
      MenuItemDraft(
        categoryId: category,
        name: 'Ndolé crevettes',
        priceXaf: 5000,
        description: 'Arachides, crevettes, plantain',
      ),
      staffId: owner,
    );
    await expectLater(
      menu.saveItem(
        MenuItemDraft(
          categoryId: category,
          name: 'NDOLE crevettes',
          priceXaf: 1,
        ),
        staffId: owner,
      ),
      throwsA(isA<MenuException>()),
    );
    final item = (await catalog()).item(id)!;
    expect(item.description, 'Arachides, crevettes, plantain');
    final outbox = await db.select(db.syncOutbox).get();
    expect(
      outbox.map((e) => e.entityTable),
      containsAll(['menu_categories', 'menu_items']),
    );
  });

  test(
    'variantes et options : création, modification, audit des prix',
    () async {
      final category = await plats();
      final groupId = await menu.saveOptionGroup(
        const OptionGroupDraft(
          name: 'Accompagnement',
          minSelect: 1,
          options: [
            OptionDraft(name: 'Frites'),
            OptionDraft(name: 'Plantain', priceDeltaXaf: 500),
          ],
        ),
        staffId: owner,
      );
      final id = await menu.saveItem(
        MenuItemDraft(
          categoryId: category,
          name: 'Poulet DG',
          priceXaf: 0,
          variants: const [
            VariantDraft(name: 'Demi', priceXaf: 3500),
            VariantDraft(name: 'Entier', priceXaf: 6500),
          ],
          optionGroupIds: [groupId],
        ),
        staffId: owner,
      );
      var item = (await catalog()).item(id)!;
      expect(item.priceXaf, 3500);
      expect(item.variants.map((v) => v.name), ['Demi', 'Entier']);
      expect(item.optionGroupIds, [groupId]);
      expect((await catalog()).group(groupId)!.usedBy, 1);

      // Hausse du prix de l'entier, suppression du demi, groupe détaché.
      final entier = item.variants.last;
      await menu.saveItem(
        MenuItemDraft(
          id: id,
          categoryId: category,
          name: 'Poulet DG',
          priceXaf: 0,
          variants: [
            VariantDraft(id: entier.id, name: 'Entier', priceXaf: 7000),
            const VariantDraft(name: 'Géant', priceXaf: 9000),
          ],
        ),
        staffId: owner,
      );
      item = (await catalog()).item(id)!;
      expect(item.variants.map((v) => v.name), ['Entier', 'Géant']);
      expect(item.priceXaf, 7000);
      expect(item.optionGroupIds, isEmpty);
      final changes = await audit(AuditAction.menuPriceChanged);
      expect(changes, hasLength(1));
      expect(changes.single.staffId, owner);
      final details =
          jsonDecode(changes.single.details) as Map<String, Object?>;
      expect(details['ancienPrix'], 6500);
      expect(details['nouveauPrix'], 7000);

      // Le groupe se rattache de nouveau sans doublon de lien.
      await menu.saveItem(
        MenuItemDraft(
          id: id,
          categoryId: category,
          name: 'Poulet DG',
          priceXaf: 0,
          variants: [
            for (final v in item.variants)
              VariantDraft(id: v.id, name: v.name, priceXaf: v.priceXaf),
          ],
          optionGroupIds: [groupId],
        ),
        staffId: owner,
      );
      expect((await catalog()).item(id)!.optionGroupIds, [groupId]);
      expect(await db.select(db.menuItemOptionGroups).get(), hasLength(1));
    },
  );

  test('un prix modifié sur un article simple est audité', () async {
    final category = await plats();
    final id = await menu.saveItem(
      MenuItemDraft(categoryId: category, name: 'Eru', priceXaf: 3500),
      staffId: owner,
    );
    await menu.saveItem(
      MenuItemDraft(id: id, categoryId: category, name: 'Eru', priceXaf: 4000),
      staffId: owner,
    );
    final entry = (await audit(AuditAction.menuPriceChanged)).single;
    expect(entry.amountXaf, 4000);
    expect(entry.entityId, id);
  });

  test('retirer un article : audit, tickets passés intacts', () async {
    final category = await plats();
    final id = await menu.saveItem(
      MenuItemDraft(categoryId: category, name: 'Achu', priceXaf: 4000),
      staffId: owner,
    );
    final pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    final order = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(order, id);
    await menu.archiveItem(id, staffId: owner);
    expect((await catalog()).item(id), isNull);
    expect((await pos.watchMenu().first).items, isEmpty);
    final ticket = (await pos.watchOrder(order).first)!;
    expect(ticket.lines.single.name, 'Achu');
    expect(ticket.lines.single.unitPriceXaf, 4000);
    final removed = (await audit(AuditAction.menuItemRemoved)).single;
    expect(removed.entityId, id);
  });

  test('une catégorie non vide ne se retire qu’avec ses articles', () async {
    final category = await plats();
    await menu.saveItem(
      MenuItemDraft(categoryId: category, name: 'Eru', priceXaf: 3500),
      staffId: owner,
    );
    await expectLater(
      menu.archiveCategory(category, staffId: owner),
      throwsA(isA<MenuException>()),
    );
    expect(
      await menu.archiveCategory(category, staffId: owner, withItems: true),
      1,
    );
    expect(
      await catalog(),
      isA<MenuCatalog>().having((c) => c.isEmpty, 'vide', isTrue),
    );
  });

  test('réordonne catégories et articles', () async {
    final a = await plats();
    final b = await menu.createCategory('Boissons', staffId: owner);
    await menu.moveCategory(b, -1, staffId: owner);
    expect((await catalog()).categories.map((c) => c.id), [b, a]);
    final x = await menu.saveItem(
      MenuItemDraft(categoryId: a, name: 'Zébu', priceXaf: 1),
      staffId: owner,
    );
    final y = await menu.saveItem(
      MenuItemDraft(categoryId: a, name: 'Achu', priceXaf: 1),
      staffId: owner,
    );
    // Ordre de saisie, puis déplacement explicite.
    expect((await catalog()).itemsOf(a).map((i) => i.id), [x, y]);
    await menu.moveItem(y, -1, staffId: owner);
    expect((await catalog()).itemsOf(a).map((i) => i.id), [y, x]);
  });

  test(
    'duplique un article avec variantes, options et fiche technique',
    () async {
      final category = await plats();
      final id = await menu.saveItem(
        MenuItemDraft(
          categoryId: category,
          name: 'Poisson braisé',
          priceXaf: 0,
          variants: const [VariantDraft(name: 'Moyen', priceXaf: 7000)],
        ),
        staffId: owner,
      );
      final inventory = DriftInventoryRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: 'device-1',
      );
      final fish = await inventory.createItem(
        name: 'Bar',
        unit: StockUnit.piece,
        unitCostXaf: 2500,
      );
      await inventory.setRecipeIngredient(
        menuItemId: id,
        stockItemId: fish,
        quantity: 1,
      );
      final copyId = await menu.duplicateItem(id, staffId: owner);
      final copy = (await catalog()).item(copyId)!;
      expect(copy.name, 'Poisson braisé (copie)');
      expect(copy.variants.single.priceXaf, 7000);
      expect(copy.recipeCostXaf, 2500);
      // Sans stock, l'ingrédient manque.
      expect(copy.missingIngredients, ['Bar']);
      expect(copy.foodCostRatio, closeTo(2500 / 7000, 1e-9));
    },
  );

  test('importe une carte : crée, met à jour, signale les erreurs', () async {
    final category = await plats();
    await menu.saveItem(
      MenuItemDraft(categoryId: category, name: 'Eru', priceXaf: 3500),
      staffId: owner,
    );
    final result = await menu.importMenu(
      'Catégorie;Article;Prix;Cuisine\n'
      'Plats;Eru;3800\n'
      'plats;Achu;4000\n'
      'Boissons;Bière 65 cl;1000;non\n'
      'Boissons;Bière 65 cl;1100;non\n'
      'Boissons;Jus;??',
      staffId: owner,
    );
    expect(result.created, 2);
    expect(result.updated, 1);
    expect(result.categoriesCreated, 1);
    expect(result.errors.map((e) => e.line), [5, 6]);
    final c = await catalog();
    expect(c.categories.map((x) => x.name), ['Plats', 'Boissons']);
    final beer = c.items.firstWhere((i) => i.name == 'Bière 65 cl');
    expect(beer.sendToKitchen, isFalse);
    expect(beer.priceXaf, 1000);
    expect(await audit(AuditAction.menuPriceChanged), hasLength(1));
  });

  test('retirer un groupe le détache des articles', () async {
    final category = await plats();
    final g = await menu.saveOptionGroup(
      const OptionGroupDraft(
        name: 'Piment',
        options: [OptionDraft(name: 'Oui')],
      ),
      staffId: owner,
    );
    final id = await menu.saveItem(
      MenuItemDraft(
        categoryId: category,
        name: 'Eru',
        priceXaf: 3500,
        optionGroupIds: [g],
      ),
      staffId: owner,
    );
    await menu.archiveOptionGroup(g, staffId: owner);
    final c = await catalog();
    expect(c.optionGroups, isEmpty);
    expect(c.item(id)!.optionGroupIds, isEmpty);
  });

  group('caisse', () {
    late DriftPosRepository pos;
    late String item;
    late String group;
    late String entier;

    setUp(() async {
      pos = DriftPosRepository(
        db: db,
        ids: ids,
        clock: clock,
        deviceId: 'device-1',
      );
      final category = await plats();
      group = await menu.saveOptionGroup(
        const OptionGroupDraft(
          name: 'Accompagnement',
          minSelect: 1,
          options: [
            OptionDraft(name: 'Frites'),
            OptionDraft(name: 'Plantain', priceDeltaXaf: 500),
          ],
        ),
        staffId: owner,
      );
      item = await menu.saveItem(
        MenuItemDraft(
          categoryId: category,
          name: 'Poulet DG',
          priceXaf: 0,
          variants: const [
            VariantDraft(name: 'Demi', priceXaf: 3500),
            VariantDraft(name: 'Entier', priceXaf: 6500),
          ],
          optionGroupIds: [group],
        ),
        staffId: owner,
      );
      entier = (await catalog()).item(item)!.variants.last.id;
    });

    test('expose variantes et options, prix « dès »', () async {
      final entry = (await pos.watchMenu().first).items.single;
      expect(entry.needsChoice, isTrue);
      expect(entry.fromPriceXaf, 3500);
      expect(entry.optionGroups.single.options, hasLength(2));
    });

    test('la ligne porte le libellé et le prix choisis', () async {
      final c = await catalog();
      final plantain = c.group(group)!.options.last.id;
      final order = await pos.openOrder(type: OrderType.dineIn);
      await expectLater(pos.addItem(order, item), throwsA(isA<PosException>()));
      final selection = MenuSelection(variantId: entier, optionIds: [plantain]);
      await pos.addItem(order, item, selection: selection);
      await pos.addItem(order, item, selection: selection);
      final frites = c.group(group)!.options.first.id;
      await pos.addItem(
        order,
        item,
        selection: MenuSelection(variantId: entier, optionIds: [frites]),
      );
      final ticket = (await pos.watchOrder(order).first)!;
      expect(ticket.lines.map((l) => (l.name, l.unitPriceXaf, l.quantity)), [
        ('Poulet DG (Entier) + Plantain', 7000, 2),
        ('Poulet DG (Entier) + Frites', 6500, 1),
      ]);
      expect(ticket.totalXaf, 20500);
    });

    test('masque un article dont toutes les variantes manquent', () async {
      final variants = (await catalog()).item(item)!.variants;
      for (final v in variants) {
        await menu.setVariantAvailability(
          v.id,
          available: false,
          staffId: cashier,
        );
      }
      expect((await pos.watchMenu().first).items, isEmpty);
      await menu.setVariantAvailability(
        variants.first.id,
        available: true,
        staffId: cashier,
      );
      final entry = (await pos.watchMenu().first).items.single;
      expect(entry.variants.single.name, 'Demi');
    });

    test('une option en rupture n’est plus proposée', () async {
      final frites = (await catalog()).group(group)!.options.first.id;
      await menu.setOptionAvailability(
        frites,
        available: false,
        staffId: cashier,
      );
      final entry = (await pos.watchMenu().first).items.single;
      expect(entry.optionGroups.single.options.map((o) => o.name), [
        'Plantain',
      ]);
      final order = await pos.openOrder(type: OrderType.dineIn);
      await expectLater(
        pos.addItem(
          order,
          item,
          selection: MenuSelection(variantId: entier, optionIds: [frites]),
        ),
        throwsA(isA<PosException>()),
      );
    });
  });

  test('les nouvelles tables de la carte sont synchronisées', () async {
    final rows = await db
        .customSelect('SELECT DISTINCT entity_table FROM sync_outbox')
        .map((r) => r.read<String>('entity_table'))
        .get();
    expect(rows, isNot(contains('menu_item_variants')));
    final category = await plats();
    await menu.saveItem(
      MenuItemDraft(
        categoryId: category,
        name: 'Bière',
        priceXaf: 0,
        variants: const [VariantDraft(name: '65 cl', priceXaf: 1000)],
      ),
      staffId: owner,
    );
    final after = await (db.select(
      db.syncOutbox,
    )..where((e) => e.entityTable.equals('menu_item_variants'))).get();
    expect(after, hasLength(1));
  });

  test('la synchro propage une valeur remise à nul (restauration)', () async {
    final id = await plats();
    final table = syncTables(db)['menu_categories']!;
    final row = (await db.select(db.menuCategories).get()).single;
    await table.write(
      db,
      row.copyWith(deletedAt: Value(clock.now()), updatedAt: clock.now()),
    );
    expect((await catalog()).categories, isEmpty);
    await table.write(db, row.copyWith(deletedAt: const Value(null)));
    expect((await catalog()).categories.single.id, id);
  });
}
