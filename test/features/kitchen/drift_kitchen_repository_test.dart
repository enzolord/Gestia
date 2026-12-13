import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/data/drift_kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;
  late DriftKitchenRepository kitchen;
  late PosMenu menu;

  String itemId(String name) => menu.items.firstWhere((i) => i.name == name).id;

  Future<List<KitchenTicket>> tickets() => kitchen.watchTickets().first;

  void tick([int minutes = 1]) =>
      clock.current = clock.current.add(Duration(minutes: minutes));

  /// Ouvre un ticket avec [items] et l'envoie en cuisine.
  Future<String> sendOrder(List<String> items, {String? tableId}) async {
    final id = await pos.openOrder(type: OrderType.dineIn, tableId: tableId);
    for (final name in items) {
      await pos.addItem(id, itemId(name));
    }
    await pos.sendToKitchen(id);
    return id;
  }

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    const ids = UuidV7Generator();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    ).seedIfEmpty();
    pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    );
    kitchen = DriftKitchenRepository(db: db, clock: clock);
    menu = await pos.watchMenu().first;
  });

  tearDown(() => db.close());

  test('affiche les plats envoyés, sans brouillons ni boissons', () async {
    final tables = await pos.tables();
    final id = await sendOrder([
      'Poulet DG',
      'Poulet DG',
      'Bière 65 cl',
    ], tableId: tables.first.id);
    await pos.addItem(id, itemId('Eru')); // brouillon, pas encore envoyé

    final board = await tickets();
    expect(board, hasLength(1));
    final ticket = board.single;
    expect(ticket.ticketNumber, 'C1-0001');
    expect(ticket.tableLabel, tables.first.label);
    expect(ticket.lines.map((l) => (l.name, l.quantity)), [('Poulet DG', 2)]);
    expect(ticket.status, KitchenStatus.pending);
  });

  test('trie les bons du plus ancien au plus récent', () async {
    await sendOrder(['Eru']);
    tick();
    await sendOrder(['Poulet DG']);
    expect((await tickets()).map((t) => t.ticketNumber), [
      'C1-0001',
      'C1-0002',
    ]);
  });

  test('fait avancer un plat, revient en arrière, retire le servi', () async {
    final id = await sendOrder(['Eru', 'Poulet DG']);
    final lines = (await tickets()).single.lines;

    tick();
    await kitchen.advanceLine(lines.first.id);
    var ticket = (await tickets()).single;
    expect(ticket.lines.first.status, KitchenStatus.preparing);
    expect(ticket.status, KitchenStatus.pending);

    await kitchen.revertLine(lines.first.id);
    expect((await tickets()).single.lines.first.status, KitchenStatus.pending);
    await expectLater(
      kitchen.revertLine(lines.first.id),
      throwsA(isA<KitchenException>()),
    );

    await kitchen.advanceTicket(id); // tout en cours
    await kitchen.advanceTicket(id); // tout prêt
    ticket = (await tickets()).single;
    expect(ticket.isReady, isTrue);

    await kitchen.advanceTicket(id); // servi
    expect(await tickets(), isEmpty);
    await expectLater(
      kitchen.advanceLine(lines.first.id),
      throwsA(isA<KitchenException>()),
    );
  });

  test('n’avance que les plats les moins avancés du bon', () async {
    final id = await sendOrder(['Eru', 'Poulet DG']);
    final first = (await tickets()).single.lines.first;
    await kitchen.advanceLine(first.id); // Eru en cours
    await kitchen.advanceTicket(id); // Poulet DG rattrape
    final lines = (await tickets()).single.lines;
    expect(lines.map((l) => l.status), [
      KitchenStatus.preparing,
      KitchenStatus.preparing,
    ]);
  });

  test('regroupe les ajouts sur le même bon', () async {
    final id = await sendOrder(['Eru']);
    tick(5);
    await pos.addItem(id, itemId('Poulet DG'));
    await pos.sendToKitchen(id);
    final ticket = (await tickets()).single;
    expect(ticket.lines, hasLength(2));
    expect(ticket.isAddition(ticket.lines.last), isTrue);
  });

  test('garde les plats d’un ticket déjà encaissé', () async {
    final id = await sendOrder(['Eru']);
    await pos.payCash(id, receivedXaf: 100000);
    expect(await tickets(), hasLength(1));
    await kitchen.advanceTicket(id);
    expect((await tickets()).single.status, KitchenStatus.preparing);
  });

  test('refuse un plat jamais envoyé', () async {
    final id = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(id, itemId('Eru'));
    final line = (await pos.watchOrder(id).first)!.lines.single;
    await expectLater(
      kitchen.advanceLine(line.id),
      throwsA(isA<KitchenException>()),
    );
  });

  test('journalise uniquement le changement d’avancement', () async {
    await sendOrder(['Eru']);
    final line = (await tickets()).single.lines.single;
    final before = await (db.select(
      db.orderLines,
    )..where((l) => l.id.equals(line.id))).getSingle();
    tick();
    await kitchen.advanceLine(line.id);

    final entry = (await OutboxRecorder(db, clock).pending()).last;
    expect(entry.entityTable, 'order_lines');
    final payload = jsonDecode(entry.payload) as Map<String, Object?>;
    final changed = {
      for (final MapEntry(:key, :value) in before.toJson().entries)
        if (payload[key] != value) key,
    };
    expect(changed, {'kitchenStatus', 'updatedAt'});
  });

  test('la caisse serveur accepte l’avancement venu de la cuisine', () async {
    // La cuisine reçoit le bon de la caisse, puis le fait avancer.
    final kitchenDb = createTestDatabase();
    addTearDown(kitchenDb.close);
    final replica = SyncApplier(kitchenDb, clock, authority: false);
    final server = SyncApplier(db, clock, authority: true);

    Future<List<ApplyResult>> ship(AppDatabase from, SyncApplier to) async {
      final outbox = OutboxRecorder(from, clock);
      final entries = await outbox.pending();
      final results = [
        for (final e in entries)
          await to.apply(
            SyncChange(
              seq: e.seq,
              table: e.entityTable,
              entityId: e.entityId,
              operation: e.operation.name,
              data: jsonDecode(e.payload) as Map<String, Object?>,
            ),
            originDeviceId: 'autre',
          ),
      ];
      await outbox.markSynced(entries.map((e) => e.seq));
      return results;
    }

    await sendOrder(['Eru']);
    await ship(db, replica);
    final onKitchen = DriftKitchenRepository(db: kitchenDb, clock: clock);
    final line = (await onKitchen.watchTickets().first).single.lines.single;

    tick();
    await onKitchen.advanceLine(line.id);
    final results = await ship(kitchenDb, server);
    expect(results.map((r) => r.status), [ApplyStatus.applied]);
    expect(
      (await tickets()).single.lines.single.status,
      KitchenStatus.preparing,
    );
  });
}
