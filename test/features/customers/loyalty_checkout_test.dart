import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftPosRepository pos;
  late DriftCustomerRepository customers;
  late PosMenu menu;
  late Customer awa;
  final clock = FixedClock(DateTime.utc(2026, 12, 13, 12));

  setUp(() async {
    db = createTestDatabase();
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
    customers = DriftCustomerRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
    );
    menu = await pos.watchMenu().first;
    awa = await customers.create(fullName: 'Awa', phone: '699000001');
  });

  tearDown(() => db.close());

  /// Ticket avec le plat le plus cher, associé à Awa.
  Future<(String, int)> ticketForAwa() async {
    final item = menu.items.reduce((a, b) => a.priceXaf >= b.priceXaf ? a : b);
    final id = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(id, item.id);
    await pos.attachCustomer(id, awa.id);
    return (id, item.priceXaf);
  }

  test('le programme calcule gains et plafonds', () {
    const p = LoyaltyProgram();
    expect(p.pointsEarned(6550), 65);
    expect(p.pointsEarned(0), 0);
    expect(p.maxRedeemable(balance: 49, totalXaf: 5000), 0);
    expect(p.maxRedeemable(balance: 300, totalXaf: 5000), 300);
    expect(p.maxRedeemable(balance: 5000, totalXaf: 400), 200);
  });

  test('associe le client au ticket et l’affiche avec son solde', () async {
    final (id, _) = await ticketForAwa();
    final order = (await pos.watchOrder(id).first)!;
    expect(order.customer?.name, 'Awa');
    expect(order.customer?.loyaltyPoints, 0);

    await pos.attachCustomer(id, null);
    expect((await pos.watchOrder(id).first)!.customer, isNull);
  });

  test('crédite les points à l’encaissement et lie le ticket', () async {
    final (id, price) = await ticketForAwa();
    final receipt = await pos.payCash(id, receivedXaf: price);
    final expected = const LoyaltyProgram().pointsEarned(price);
    expect(receipt.pointsEarned, expected);

    final c = (await customers.findById(awa.id))!;
    expect(c.loyaltyPoints, expected);
    expect(c.visitCount, 1);
    expect(c.totalSpentXaf, price);
    final tickets = await customers.watchTickets(awa.id).first;
    expect(tickets.single.orderId, id);
    final ledger = await customers.watchLoyalty(awa.id).first;
    expect(ledger.single.kind, LoyaltyKind.earn);
    expect(ledger.single.ticketNumber, tickets.single.ticketNumber);
    final outbox = await db.select(db.syncOutbox).get();
    expect(
      outbox.where((e) => e.entityTable == 'loyalty_transactions'),
      hasLength(1),
    );
  });

  test('utilise les points en réduction, sans en gagner dessus', () async {
    const program = LoyaltyProgram();
    // Solde de départ : plusieurs tickets payés.
    for (var i = 0; i < 3; i++) {
      final (id, price) = await ticketForAwa();
      await pos.payCash(id, receivedXaf: price);
    }
    final balance = (await customers.findById(awa.id))!.loyaltyPoints;
    expect(balance, greaterThanOrEqualTo(program.minRedeemPoints));

    final (id, price) = await ticketForAwa();
    final redeem = program.maxRedeemable(balance: balance, totalXaf: price);
    final discount = program.discountXaf(redeem);
    final receipt = await pos.payCash(
      id,
      receivedXaf: price - discount,
      redeemPoints: redeem,
    );
    expect(receipt.dueXaf, price - discount);
    expect(receipt.changeXaf, 0);

    final payments = await (db.select(
      db.payments,
    )..where((p) => p.orderId.equals(id))).get();
    expect(
      {for (final p in payments) p.method: p.amountXaf},
      {PaymentMethod.loyalty: discount, PaymentMethod.cash: price - discount},
    );
    final after = (await customers.findById(awa.id))!.loyaltyPoints;
    expect(after, balance - redeem + program.pointsEarned(price - discount));
  });

  test('refuse plus de points que le solde', () async {
    final (id, price) = await ticketForAwa();
    await expectLater(
      pos.payCash(id, receivedXaf: price, redeemPoints: 100),
      throwsA(isA<PosException>()),
    );
    final order = (await pos.watchOrder(id).first)!;
    expect(order.status, isNot(OrderStatus.paid));
    expect(await db.select(db.loyaltyTransactions).get(), isEmpty);
  });

  test('refuse l’utilisation de points sans client', () async {
    final id = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(id, menu.items.first.id);
    await expectLater(
      pos.payCash(id, receivedXaf: 100000, redeemPoints: 50),
      throwsA(isA<PosException>()),
    );
  });
}
