import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_client_engine.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/sync/sync_server_engine.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

import '../../helpers/memory_connection.dart';
import '../../helpers/test_database.dart';

const key = 'resto-1234';

/// Un appareil du restaurant : sa base, son horloge, sa caisse.
class Node {
  Node(this.deviceId, this.clock) : db = createTestDatabase() {
    pos = DriftPosRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: deviceId,
    );
  }

  final String deviceId;
  final FixedClock clock;
  final AppDatabase db;
  late final DriftPosRepository pos;

  OutboxRecorder get outbox => OutboxRecorder(db, clock);

  Future<List<OrderRow>> orders() => db.select(db.orders).get();

  Future<OrderLineRow?> line(String id) => (db.select(
    db.orderLines,
  )..where((l) => l.id.equals(id))).getSingleOrNull();
}

/// Session client en cours.
class Link {
  Link(this.client, this.result);

  final MemoryConnection client;
  final Future<ClientSessionResult> result;

  Future<ClientSessionResult> close() async {
    await client.close();
    return await result;
  }
}

void main() {
  late FixedClock clock;
  late Node server;
  late Node tablet;
  late Node kitchen;
  late SyncServerEngine engine;
  final rejections = <String>[];

  setUp(() async {
    rejections.clear();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    server = Node('srv', clock);
    tablet = Node('tab', clock);
    kitchen = Node('kds', clock);
    engine = SyncServerEngine(
      db: server.db,
      clock: clock,
      deviceId: server.deviceId,
      networkKey: key,
    );
    await DemoMenuSeeder(
      db: server.db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: server.deviceId,
    ).seedIfEmpty();
  });

  tearDown(() async {
    await engine.stop();
    for (final n in [server, tablet, kitchen]) {
      await n.db.close();
    }
  });

  Link connect(Node node, {String networkKey = key}) {
    final (client, serverSide) = MemoryConnection.pair();
    unawaited(engine.handle(serverSide));
    final run = SyncClientEngine(
      db: node.db,
      clock: clock,
      deviceId: node.deviceId,
      networkKey: networkKey,
      onRejectedChange: rejections.add,
    ).run(client);
    return Link(client, run);
  }

  Future<void> synced(Node node) =>
      eventually(() async => (await node.outbox.pending()).isEmpty);

  Future<String> firstItemId(Node node, {bool kitchenItem = true}) async {
    final items = await (node.db.select(
      node.db.menuItems,
    )..where((i) => i.sendToKitchen.equals(kitchenItem))).get();
    return items.first.id;
  }

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('la tablette reçoit la carte puis envoie une commande à la cuisine', () async {
    final watch = engine.serve(const Stream.empty());
    final tabLink = connect(tablet);
    final kdsLink = connect(kitchen);

    // Rattrapage : la carte créée sur la caisse arrive sur la tablette.
    await eventually(
      () async =>
          (await tablet.db.select(tablet.db.menuItems).get()).isNotEmpty,
    );

    final orderId = await tablet.pos.openOrder(type: OrderType.dineIn);
    await tablet.pos.addItem(orderId, await firstItemId(tablet));
    await tablet.pos.sendToKitchen(orderId);
    await synced(tablet);

    final onServer = await server.orders();
    expect(onServer.single.id, orderId);
    expect(onServer.single.status, OrderStatus.sentToKitchen);

    // Direct : l'écran cuisine reçoit la ligne envoyée, relayée par la caisse.
    await eventually(() async {
      final lines = await kitchen.db.select(kitchen.db.orderLines).get();
      return lines.length == 1 && lines.single.sentToKitchenAt != null;
    });
    expect(engine.currentPeers.map((p) => p.deviceId), {'tab', 'kds'});

    await tabLink.close();
    await kdsLink.close();
    await watch.cancel();
  });

  test(
    'une ligne partie en cuisine ne peut pas être modifiée à distance',
    () async {
      final watch = engine.serve(const Stream.empty());
      final link = connect(tablet);
      await eventually(
        () async =>
            (await tablet.db.select(tablet.db.menuItems).get()).isNotEmpty,
      );
      final orderId = await tablet.pos.openOrder(type: OrderType.dineIn);
      await tablet.pos.addItem(orderId, await firstItemId(tablet));
      await tablet.pos.sendToKitchen(orderId);
      await synced(tablet);

      // Appareil trafiqué : il réduit la quantité d'une ligne déjà envoyée.
      final sent = (await tablet.db.select(tablet.db.orderLines).get()).single;
      clock.current = clock.current.add(const Duration(minutes: 1));
      final tampered = sent.copyWith(quantity: 5, updatedAt: clock.current);
      await tablet.db.update(tablet.db.orderLines).replace(tampered);
      await tablet.outbox.record(
        table: 'order_lines',
        entityId: sent.id,
        operation: SyncOperation.upsert,
        payload: tampered.toJson(),
      );
      await synced(tablet);

      expect((await server.line(sent.id))!.quantity, 1);
      expect(rejections, [contains('cuisine')]);
      // Correction : la tablette revient à la version de la caisse.
      await eventually(() async => (await tablet.line(sent.id))!.quantity == 1);

      // L'avancement en cuisine reste autorisé.
      clock.current = clock.current.add(const Duration(minutes: 1));
      final ready = sent.copyWith(
        kitchenStatus: KitchenStatus.ready,
        updatedAt: clock.current,
      );
      await tablet.db.update(tablet.db.orderLines).replace(ready);
      await tablet.outbox.record(
        table: 'order_lines',
        entityId: sent.id,
        operation: SyncOperation.upsert,
        payload: ready.toJson(),
      );
      await synced(tablet);
      expect((await server.line(sent.id))!.kitchenStatus, KitchenStatus.ready);

      await link.close();
      await watch.cancel();
    },
  );

  test(
    'un ticket encaissé ne peut plus recevoir d’articles hors ligne',
    () async {
      final watch = engine.serve(const Stream.empty());
      var link = connect(tablet);
      await eventually(
        () async =>
            (await tablet.db.select(tablet.db.menuItems).get()).isNotEmpty,
      );
      final orderId = await tablet.pos.openOrder(type: OrderType.dineIn);
      final itemId = await firstItemId(tablet);
      await tablet.pos.addItem(orderId, itemId);
      await synced(tablet);
      await eventually(() async => (await server.orders()).length == 1);
      await link.close();

      // Pendant la coupure : la caisse encaisse, la tablette ajoute un article.
      clock.current = clock.current.add(const Duration(minutes: 1));
      await server.pos.payCash(orderId, receivedXaf: 100000);
      clock.current = clock.current.add(const Duration(minutes: 1));
      await tablet.pos.addItem(
        orderId,
        await firstItemId(tablet, kitchenItem: false),
      );

      link = connect(tablet);
      await synced(tablet);
      final serverLines = await server.db.select(server.db.orderLines).get();
      expect(serverLines, hasLength(1));
      expect(rejections, isNotEmpty);
      // La tablette se réaligne : ticket encaissé, article refusé masqué.
      await eventually(() async {
        final order = (await tablet.orders()).single;
        final visible = await (tablet.db.select(
          tablet.db.orderLines,
        )..where((l) => l.deletedAt.isNull())).get();
        return order.status == OrderStatus.paid && visible.length == 1;
      });

      await link.close();
      await watch.cancel();
    },
  );

  test('refuse un encaissement sans paiement correspondant', () async {
    final link = connect(tablet);
    await eventually(
      () async =>
          (await tablet.db.select(tablet.db.menuItems).get()).isNotEmpty,
    );
    final orderId = await tablet.pos.openOrder(type: OrderType.dineIn);
    await tablet.pos.addItem(orderId, await firstItemId(tablet));
    await synced(tablet);

    final order = (await tablet.orders()).single;
    clock.current = clock.current.add(const Duration(minutes: 1));
    final forged = order.copyWith(
      status: OrderStatus.paid,
      updatedAt: clock.current,
    );
    await tablet.outbox.record(
      table: 'orders',
      entityId: orderId,
      operation: SyncOperation.upsert,
      payload: forged.toJson(),
    );
    await synced(tablet);
    expect((await server.orders()).single.status, OrderStatus.open);
    expect(rejections.single, contains('paiement'));
    await link.close();
  });

  test('reprend après une coupure à partir de son curseur', () async {
    final watch = engine.serve(const Stream.empty());
    var link = connect(kitchen);
    await eventually(
      () async =>
          (await kitchen.db.select(kitchen.db.menuItems).get()).isNotEmpty,
    );
    await link.close();
    final cursor = await (kitchen.db.select(
      kitchen.db.localSettings,
    )..where((s) => s.key.equals(SyncClientEngine.cursorKey))).getSingle();
    expect(cursor.value, startsWith('srv:'));

    final orderId = await server.pos.openOrder(type: OrderType.dineIn);
    link = connect(kitchen);
    await eventually(() async => (await kitchen.orders()).isNotEmpty);
    expect((await kitchen.orders()).single.id, orderId);

    // Seules les nouveautés ont été renvoyées, pas toute la carte.
    final batches = link.client.sent;
    expect(batches.first, isA<HelloMessage>());
    final serverSent = await _received(link);
    expect(serverSent.every((c) => c.table != 'menu_items'), isTrue);
    await link.close();
    await watch.cancel();
  });

  group('versions et sécurité', () {
    Future<ClientSessionResult> hello(HelloMessage message) async {
      final (client, serverSide) = MemoryConnection.pair();
      unawaited(engine.handle(serverSide));
      final reply = client.messages.first;
      client.send(message);
      final first = await reply;
      await client.close();
      return switch (first) {
        WelcomeMessage() => ClientSessionResult(welcome: first),
        RejectMessage() => ClientSessionResult(rejection: first),
        _ => const ClientSessionResult(),
      };
    }

    test('refuse un code réseau incorrect', () async {
      final result = await connect(tablet, networkKey: 'faux').result;
      expect(result.rejection?.code, RejectCode.badNetworkKey);
      expect(engine.currentPeers, isEmpty);
    });

    test('négocie la plus haute version commune', () async {
      final result = await hello(
        const HelloMessage(
          deviceId: 'futur',
          schemaVersion: 9,
          maxProtocol: 7,
          networkKey: key,
        ),
      );
      expect(result.welcome?.protocol, SyncProtocol.current);
    });

    test('refuse un appareil trop ancien avec un message clair', () async {
      final result = await hello(
        const HelloMessage(
          deviceId: 'ancien',
          schemaVersion: 1,
          minProtocol: 1,
          maxProtocol: 1,
          networkKey: key,
        ),
      );
      expect(result.rejection?.code, RejectCode.protocolMismatch);
      expect(result.rejection?.reason, contains('mettez à jour'));
    });

    test('tolère les champs et tables d’une version plus récente', () async {
      final watch = engine.serve(const Stream.empty());
      final (client, serverSide) = MemoryConnection.pair();
      unawaited(engine.handle(serverSide));
      client.send(
        const HelloMessage(
          deviceId: 'futur',
          schemaVersion: 9,
          networkKey: key,
        ),
      );
      final category =
          (await server.db.select(server.db.menuCategories).get()).first;
      clock.current = clock.current.add(const Duration(minutes: 1));
      final acks = client.messages.where((m) => m is AckMessage).first;
      client.send(
        ChangeBatchMessage(
          changes: [
            SyncChange(
              seq: 1,
              table: 'menu_categories',
              entityId: category.id,
              operation: 'upsert',
              // Version ancienne ou récente : champs absents et inconnus.
              data: {
                'name': 'Grillades',
                'updatedAt': clock.current.millisecondsSinceEpoch,
                'colorHex': '#FF0000',
              },
            ),
            const SyncChange(
              seq: 2,
              table: 'loyalty_cards',
              entityId: 'card-1',
              operation: 'upsert',
              data: {'points': 10},
            ),
          ],
        ),
      );
      final ack = await acks as AckMessage;
      expect(ack.seqs, [1, 2]);
      expect(ack.rejected, isEmpty);

      final updated = await (server.db.select(
        server.db.menuCategories,
      )..where((c) => c.id.equals(category.id))).getSingle();
      expect(updated.name, 'Grillades');
      expect(updated.sortOrder, category.sortOrder);

      // Relayés tels quels aux autres appareils, champ inconnu compris.
      final relayed = await (server.db.select(
        server.db.syncOutbox,
      )..where((o) => o.originDeviceId.equals('futur'))).get();
      expect(relayed.map((e) => e.entityTable), [
        'menu_categories',
        'loyalty_cards',
      ]);
      expect(
        jsonDecode(relayed.first.payload),
        containsPair('colorHex', '#FF0000'),
      );
      await client.close();
      await watch.cancel();
    });
  });

  test('met en attente une ligne reçue avant sa commande', () async {
    final (client, serverSide) = MemoryConnection.pair();
    unawaited(engine.handle(serverSide));
    client.send(
      const HelloMessage(deviceId: 'tab', schemaVersion: 3, networkKey: key),
    );
    final orderId = await tablet.pos.openOrder(type: OrderType.dineIn);
    final staff = (await tablet.db.select(tablet.db.staffMembers).get()).single;
    final order = (await tablet.orders()).single;
    final item = (await server.db.select(server.db.menuItems).get()).first;
    final line = {
      'id': 'line-1',
      'orderId': orderId,
      'menuItemId': item.id,
      'nameSnapshot': item.name,
      'unitPriceXaf': item.priceXaf,
      'quantity': 1,
      'kitchenStatus': 'pending',
      'createdAt': clock.current.millisecondsSinceEpoch,
      'updatedAt': clock.current.millisecondsSinceEpoch,
      'originDeviceId': 'tab',
    };
    Future<void> sendBatch(List<SyncChange> changes) async {
      final ack = client.messages.where((m) => m is AckMessage).first;
      client.send(ChangeBatchMessage(changes: changes));
      await ack;
    }

    await sendBatch([
      SyncChange(
        seq: 1,
        table: 'order_lines',
        entityId: 'line-1',
        operation: 'upsert',
        data: line,
      ),
    ]);
    expect(await server.line('line-1'), isNull);
    expect(await server.db.select(server.db.syncInbox).get(), hasLength(1));

    await sendBatch([
      SyncChange(
        seq: 2,
        table: 'staff_members',
        entityId: staff.id,
        operation: 'upsert',
        data: staff.toJson(),
      ),
      SyncChange(
        seq: 3,
        table: 'orders',
        entityId: orderId,
        operation: 'upsert',
        data: order.toJson(),
      ),
    ]);
    expect(await server.line('line-1'), isNotNull);
    expect(await server.db.select(server.db.syncInbox).get(), isEmpty);
    await client.close();
  });
}

/// Modifications reçues par le client pendant la session [link].
Future<List<SyncChange>> _received(Link link) async => [
  for (final m in link.client.other.sent)
    if (m is ChangeBatchMessage) ...m.changes,
];
