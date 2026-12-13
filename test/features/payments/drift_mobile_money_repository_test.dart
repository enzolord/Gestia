import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/payments/data/drift_mobile_money_repository.dart';
import 'package:gestia/features/payments/data/manual_mobile_money_gateway.dart';
import 'package:gestia/features/payments/data/sandbox_mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;
  late SandboxMobileMoneyGateway gateway;
  late DriftMobileMoneyRepository momo;
  late PosMenu menu;

  String itemId(String name) => menu.items.firstWhere((i) => i.name == name).id;

  Future<PosOrder> order(String id) async => (await pos.watchOrder(id).first)!;

  Future<String> ticketWith(List<String> names) async {
    final id = await pos.openOrder(type: OrderType.dineIn);
    for (final name in names) {
      await pos.addItem(id, itemId(name));
    }
    return id;
  }

  Future<List<PaymentRow>> payments(String orderId) =>
      (db.select(db.payments)..where((p) => p.orderId.equals(orderId))).get();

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
    gateway = SandboxMobileMoneyGateway(acceptUnknownReferences: false);
    momo = DriftMobileMoneyRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'device-1',
      gateway: gateway,
    );
    menu = await pos.watchMenu().first;
  });

  tearDown(() => db.close());

  group('demande sur le téléphone du client', () {
    test('le ticket reste ouvert tant que le client n’a pas validé', () async {
      final id = await ticketWith(['Eru', 'Bière 65 cl']);
      final tx = await momo.requestPayment(
        id,
        operator: MobileMoneyOperator.mtnMomo,
        phone: '6 77 12 34 56',
      );

      expect(tx.status, MobileMoneyStatus.pending);
      expect(tx.amountXaf, 4500);
      expect(tx.phone, '+237677123456');
      expect(tx.providerReference, isNotNull);
      expect((await order(id)).status, OrderStatus.open);
      expect(await payments(id), isEmpty);
    });

    test('encaisse le ticket à la confirmation de l’opérateur', () async {
      final id = await ticketWith(['Eru']);
      final tx = await momo.requestPayment(
        id,
        operator: MobileMoneyOperator.orangeMoney,
        phone: '699123456',
      );
      final done = await momo.refresh(tx.id);

      expect(done.status, MobileMoneyStatus.successful);
      final paid = await order(id);
      expect(paid.status, OrderStatus.paid);
      expect(paid.paidXaf, 3500);
      final rows = await payments(id);
      expect(rows.single.method, PaymentMethod.orangeMoney);
      expect(rows.single.reference, tx.providerReference);
      expect(done.paymentId, rows.single.id);
      expect(paid.lines.every((l) => l.isSent), isTrue);
    });

    test('un refus laisse le ticket ouvert et sans paiement', () async {
      final id = await ticketWith(['Eru']);
      final tx = await momo.requestPayment(
        id,
        operator: MobileMoneyOperator.mtnMomo,
        phone: '677123450',
      );
      final done = await momo.refresh(tx.id);

      expect(done.status, MobileMoneyStatus.failed);
      expect(done.failureReason, 'Solde insuffisant.');
      expect((await order(id)).status, OrderStatus.open);
      expect(await payments(id), isEmpty);
    });

    test('attend tant que le client n’a pas validé', () async {
      gateway = SandboxMobileMoneyGateway(checksBeforeConfirmation: 2);
      momo = DriftMobileMoneyRepository(
        db: db,
        ids: const UuidV7Generator(),
        clock: clock,
        deviceId: 'device-1',
        gateway: gateway,
      );
      final id = await ticketWith(['Eru']);
      final tx = await momo.requestPayment(
        id,
        operator: MobileMoneyOperator.mtnMomo,
        phone: '677123456',
      );
      expect((await momo.refresh(tx.id)).status, MobileMoneyStatus.pending);
      expect((await momo.refresh(tx.id)).status, MobileMoneyStatus.successful);
    });

    test(
      'bloque le ticket pendant l’attente (anti double encaissement)',
      () async {
        final id = await ticketWith(['Eru']);
        final tx = await momo.requestPayment(
          id,
          operator: MobileMoneyOperator.mtnMomo,
          phone: '677123456',
        );

        await expectLater(
          pos.payCash(id, receivedXaf: 5000),
          throwsA(isA<PosException>()),
        );
        await expectLater(
          pos.addItem(id, itemId('Achu')),
          throwsA(isA<PosException>()),
        );
        await expectLater(pos.cancel(id), throwsA(isA<PosException>()));
        await expectLater(
          momo.requestPayment(
            id,
            operator: MobileMoneyOperator.mtnMomo,
            phone: '677123456',
          ),
          throwsA(isA<PosException>()),
        );

        await momo.cancelRequest(tx.id);
        final receipt = await pos.payCash(id, receivedXaf: 5000);
        expect(receipt.changeXaf, 1500);
      },
    );

    test(
      'sans réseau, la demande échoue et invite à la saisie manuelle',
      () async {
        gateway.online = false;
        final id = await ticketWith(['Eru']);

        await expectLater(
          momo.requestPayment(
            id,
            operator: MobileMoneyOperator.mtnMomo,
            phone: '677123456',
          ),
          throwsA(
            isA<PosException>().having(
              (e) => e.message,
              'message',
              contains('référence du SMS'),
            ),
          ),
        );
        expect((await order(id)).status, OrderStatus.open);
      },
    );

    test(
      'demande refusée par l’agrégateur : échec tracé, ticket libéré',
      () async {
        final refusing = DriftMobileMoneyRepository(
          db: db,
          ids: const UuidV7Generator(),
          clock: clock,
          deviceId: 'device-1',
          gateway: _RefusingGateway(),
        );
        final id = await ticketWith(['Eru']);

        await expectLater(
          refusing.requestPayment(
            id,
            operator: MobileMoneyOperator.orangeMoney,
            phone: '690123456',
          ),
          throwsA(
            isA<PosException>().having(
              (e) => e.message,
              'message',
              contains('Numéro invalide'),
            ),
          ),
        );
        final rows = await db.select(db.mobileMoneyTransactions).get();
        expect(rows.single.status, MobileMoneyStatus.failed);
        expect(rows.single.failureReason, 'Numéro invalide');
        // Le ticket n'est pas bloqué : une nouvelle demande est possible.
        final retry = await momo.requestPayment(
          id,
          operator: MobileMoneyOperator.mtnMomo,
          phone: '677123456',
        );
        expect(retry.status, MobileMoneyStatus.pending);
      },
    );

    test('refuse un numéro invalide et un ticket vide', () async {
      final id = await ticketWith(['Eru']);
      await expectLater(
        momo.requestPayment(
          id,
          operator: MobileMoneyOperator.mtnMomo,
          phone: '222123456',
        ),
        throwsA(isA<PosException>()),
      );
      final empty = await pos.openOrder(type: OrderType.takeaway);
      await expectLater(
        momo.requestPayment(
          empty,
          operator: MobileMoneyOperator.mtnMomo,
          phone: '677123456',
        ),
        throwsA(isA<PosException>()),
      );
    });
  });

  group('saisie manuelle hors ligne', () {
    test('encaisse le ticket avec la référence, à vérifier', () async {
      final id = await ticketWith(['Eru']);
      final tx = await momo.confirmManually(
        id,
        operator: MobileMoneyOperator.orangeMoney,
        reference: ' mp241213.1200.a1 ',
      );

      expect(tx.status, MobileMoneyStatus.toReconcile);
      expect(tx.providerReference, 'MP241213.1200.A1');
      expect((await order(id)).status, OrderStatus.paid);
      expect((await payments(id)).single.reference, 'MP241213.1200.A1');
      expect(await momo.watchNeedingAttention().first, hasLength(1));
    });

    test('une référence ne paie qu’un seul ticket', () async {
      final a = await ticketWith(['Eru']);
      final b = await ticketWith(['Eru']);
      await momo.confirmManually(
        a,
        operator: MobileMoneyOperator.orangeMoney,
        reference: 'MP241213.1200.A1',
      );

      await expectLater(
        momo.confirmManually(
          b,
          operator: MobileMoneyOperator.orangeMoney,
          reference: 'mp241213.1200.a1',
        ),
        throwsA(isA<PosException>()),
      );
      expect((await order(b)).status, OrderStatus.open);
    });

    test('refuse une référence trop courte', () async {
      final id = await ticketWith(['Eru']);
      await expectLater(
        momo.confirmManually(
          id,
          operator: MobileMoneyOperator.mtnMomo,
          reference: '123',
        ),
        throwsA(isA<PosException>()),
      );
    });
  });

  group('rapprochement', () {
    test('confirme les références connues et signale les autres', () async {
      gateway
        ..recordCustomerPayment('MP0000000001', 3500)
        ..recordCustomerPayment('MP0000000002', 1000);
      final ok = await ticketWith(['Eru']);
      final wrongAmount = await ticketWith(['Eru']);
      final unknown = await ticketWith(['Eru']);
      for (final (id, ref) in [
        (ok, 'MP0000000001'),
        (wrongAmount, 'MP0000000002'),
        (unknown, 'MP0000000099'),
      ]) {
        await momo.confirmManually(
          id,
          operator: MobileMoneyOperator.orangeMoney,
          reference: ref,
        );
      }

      final report = await momo.reconcile();

      expect(report.confirmed, 1);
      expect(report.rejected, 2);
      final attention = await momo.watchNeedingAttention().first;
      expect(
        attention.map((t) => t.status),
        everyElement(MobileMoneyStatus.rejected),
      );
      expect(
        attention.map((t) => t.failureReason),
        containsAll([
          contains('différent du ticket'),
          'Référence inconnue de l’opérateur.',
        ]),
      );
    });

    test('rattrape une demande confirmée pendant une coupure', () async {
      final id = await ticketWith(['Eru']);
      final tx = await momo.requestPayment(
        id,
        operator: MobileMoneyOperator.mtnMomo,
        phone: '677123456',
      );
      gateway.online = false;
      expect((await momo.refresh(tx.id)).status, MobileMoneyStatus.pending);
      expect((await momo.reconcile()).unreachable, 1);

      gateway.online = true;
      final report = await momo.reconcile();

      expect(report.confirmed, 1);
      expect((await order(id)).status, OrderStatus.paid);
    });
  });

  test('journalise les transactions pour la synchronisation', () async {
    final id = await ticketWith(['Eru']);
    await momo.confirmManually(
      id,
      operator: MobileMoneyOperator.mtnMomo,
      reference: 'MM0000000001',
    );
    final tables = (await db.select(db.syncOutbox).get())
        .map((e) => e.entityTable)
        .toSet();
    expect(tables, containsAll(['payments', 'mobile_money_transactions']));
  });

  group('mode manuel (sans agrégateur)', () {
    late DriftMobileMoneyRepository manual;

    setUp(() {
      manual = DriftMobileMoneyRepository(
        db: db,
        ids: const UuidV7Generator(),
        clock: clock,
        deviceId: 'device-1',
        gateway: const ManualMobileMoneyGateway(),
      );
    });

    test('aucune demande au client, référence laissée à vérifier', () async {
      final id = await ticketWith(['Eru']);
      await expectLater(
        manual.requestPayment(
          id,
          operator: MobileMoneyOperator.mtnMomo,
          phone: '677123456',
        ),
        throwsA(isA<PosException>()),
      );
      final tx = await manual.confirmManually(
        id,
        operator: MobileMoneyOperator.mtnMomo,
        reference: 'MP241213.1200.B2',
      );
      final report = await manual.reconcile();
      expect(report.confirmed + report.rejected, 0);
      expect(
        (await manual.watchTransaction(tx.id).first)!.status,
        MobileMoneyStatus.toReconcile,
      );
    });

    test('le gérant confirme un SMS reçu, journalisé', () async {
      final id = await ticketWith(['Eru']);
      final tx = await manual.confirmManually(
        id,
        operator: MobileMoneyOperator.orangeMoney,
        reference: 'MP241213.1200.C3',
      );

      final done = await manual.verifyByHand(tx.id, received: true);

      expect(done.status, MobileMoneyStatus.successful);
      expect(await manual.watchNeedingAttention().first, isEmpty);
      final audit = await db.select(db.auditEntries).get();
      expect(audit.single.action, AuditAction.mobileMoneyVerified);
      expect(audit.single.amountXaf, tx.amountXaf);
      await expectLater(
        manual.verifyByHand(tx.id, received: false),
        throwsA(isA<PosException>()),
      );
    });

    test('un SMS introuvable passe refusé et reste signalé', () async {
      final id = await ticketWith(['Eru']);
      final tx = await manual.confirmManually(
        id,
        operator: MobileMoneyOperator.orangeMoney,
        reference: 'MP241213.1200.D4',
      );

      final done = await manual.verifyByHand(tx.id, received: false);

      expect(done.status, MobileMoneyStatus.rejected);
      expect(done.failureReason, contains('Non reçu'));
      final attention = await manual.watchNeedingAttention().first;
      expect(attention.single.status, MobileMoneyStatus.rejected);
    });
  });
}

class _RefusingGateway extends SandboxMobileMoneyGateway {
  @override
  Future<String> requestPayment({
    required MobileMoneyOperator operator,
    required String phone,
    required int amountXaf,
    required String externalId,
    required String description,
  }) async => throw const MobileMoneyRequestRefused('Numéro invalide');
}
