import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;
  late PosMenu menu;

  String itemId(String name) => menu.items.firstWhere((i) => i.name == name).id;

  Future<PosOrder> order(String id) async => (await pos.watchOrder(id).first)!;

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    const ids = UuidV7Generator();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    ).seedIfEmpty();
    pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    menu = await pos.watchMenu().first;
  });

  tearDown(() => db.close());

  void tick() => clock.current = clock.current.add(const Duration(seconds: 1));

  test('expose la carte triée par catégorie', () {
    expect(menu.sections.map((s) => s.name), [
      'Plats',
      'Grillades',
      'Accompagnements',
      'Boissons',
    ]);
    expect(menu.items.first.categoryId, menu.sections.first.id);
    expect(menu.itemsOf(menu.sections.last.id), hasLength(3));
  });

  test('numérote les tickets avec le préfixe de l’appareil', () async {
    final a = await pos.openOrder(type: OrderType.takeaway);
    final b = await pos.openOrder(type: OrderType.dineIn);
    expect((await order(a)).ticketNumber, 'C1-0001');
    expect((await order(b)).ticketNumber, 'C1-0002');
  });

  test('regroupe les ajouts du même plat et calcule le total', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Poulet DG'));
    tick();
    await pos.addItem(id, itemId('Ndolé crevettes'));
    tick();
    await pos.addItem(id, itemId('Poulet DG'));

    final o = await order(id);
    expect(o.lines.map((l) => (l.name, l.quantity)), [
      ('Poulet DG', 2),
      ('Ndolé crevettes', 1),
    ]);
    expect(o.totalXaf, 18000);
    final row = await (db.select(
      db.orders,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(row.totalXaf, 18000);
  });

  test('retire une ligne quand la quantité tombe à zéro', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Eru'));
    final line = (await order(id)).lines.single;

    await pos.changeQuantity(line.id, 2);
    expect((await order(id)).lines.single.quantity, 3);

    await pos.changeQuantity(line.id, -3);
    final o = await order(id);
    expect(o.isEmpty, isTrue);
    expect(o.totalXaf, 0);
  });

  test('envoie en cuisine et fige les lignes envoyées', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Poulet DG'));
    tick();
    await pos.addItem(id, itemId('Bière 65 cl'));
    await pos.sendToKitchen(id);

    var o = await order(id);
    expect(o.status, OrderStatus.sentToKitchen);
    expect(o.hasUnsentLines, isFalse);
    final plat = o.lines.firstWhere((l) => l.name == 'Poulet DG');
    final biere = o.lines.firstWhere((l) => l.name == 'Bière 65 cl');
    expect(plat.kitchenStatus, KitchenStatus.pending);
    // Les boissons ne passent pas par la cuisine.
    expect(biere.kitchenStatus, KitchenStatus.served);

    await expectLater(
      pos.changeQuantity(plat.id, -1),
      throwsA(isA<PosException>()),
    );

    // Un nouvel ajout crée une nouvelle ligne, la ligne envoyée reste.
    tick();
    await pos.addItem(id, itemId('Poulet DG'));
    o = await order(id);
    expect(o.lines.where((l) => l.name == 'Poulet DG'), hasLength(2));
    expect(o.hasUnsentLines, isTrue);
  });

  test('refuse un envoi en cuisine sans nouvelle ligne', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await expectLater(pos.sendToKitchen(id), throwsA(isA<PosException>()));
  });

  test('encaisse en espèces, rend la monnaie et clôt le ticket', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Poulet DG'));
    tick();
    await pos.addItem(id, itemId('Plantain frit'));

    final receipt = await pos.payCash(id, receivedXaf: 10000);
    expect(receipt.totalXaf, 7500);
    expect(receipt.changeXaf, 2500);

    final o = await order(id);
    expect(o.status, OrderStatus.paid);
    expect(o.paidXaf, 7500);
    // Les lignes non envoyées partent en cuisine à l'encaissement.
    expect(o.hasUnsentLines, isFalse);
    final payment = await db.select(db.payments).getSingle();
    expect(payment.method, PaymentMethod.cash);
    expect(payment.amountXaf, 7500);
    expect(await pos.watchActiveOrders().first, isEmpty);

    await expectLater(
      pos.addItem(id, itemId('Eru')),
      throwsA(isA<PosException>()),
    );
  });

  test('refuse un montant insuffisant ou un ticket vide', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await expectLater(
      pos.payCash(id, receivedXaf: 1000),
      throwsA(isA<PosException>()),
    );
    await pos.addItem(id, itemId('Achu'));
    await expectLater(
      pos.payCash(id, receivedXaf: 3999),
      throwsA(isA<PosException>()),
    );
    expect((await order(id)).status, OrderStatus.open);
    expect(await db.select(db.payments).get(), isEmpty);
  });

  test('annule un ticket tant que rien n’est parti en cuisine', () async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Eru'));
    await pos.cancel(id);
    expect((await order(id)).status, OrderStatus.cancelled);

    final sent = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(sent, itemId('Eru'));
    await pos.sendToKitchen(sent);
    await expectLater(pos.cancel(sent), throwsA(isA<PosException>()));
  });

  test('rattache la table au ticket', () async {
    final tables = await pos.tables();
    expect(tables, hasLength(DemoMenuSeeder.tableCount));
    final id = await pos.openOrder(
      type: OrderType.dineIn,
      tableId: tables.first.id,
    );
    expect((await order(id)).tableLabel, 'Table 1');
  });

  test('journalise chaque écriture pour la synchronisation', () async {
    final before = await db.select(db.syncOutbox).get();
    final id = await pos.openOrder(type: OrderType.dineIn);
    await pos.addItem(id, itemId('Eru'));
    await pos.payCash(id, receivedXaf: 3500);

    final entries = (await db.select(db.syncOutbox).get())
        .skip(before.length)
        .map((e) => e.entityTable)
        .toSet();
    expect(
      entries,
      containsAll(['staff_members', 'orders', 'order_lines', 'payments']),
    );
  });

  test('suit les tickets en cours en direct', () async {
    final updates = pos.watchActiveOrders();
    final id = await pos.openOrder(type: OrderType.takeaway);
    expect((await updates.first).single.id, id);
  });
}
