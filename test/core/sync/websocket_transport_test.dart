import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/sync/sync_client_engine.dart';
import 'package:gestia/core/sync/sync_server_engine.dart';
import 'package:gestia/core/sync/transport/local_transport_io.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';

import '../../helpers/memory_connection.dart';
import '../../helpers/test_database.dart';

void main() {
  test('synchronise par WebSocket sur la boucle locale', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    final serverDb = createTestDatabase();
    final kitchenDb = createTestDatabase();
    addTearDown(serverDb.close);
    addTearDown(kitchenDb.close);
    await DemoMenuSeeder(
      db: serverDb,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'srv',
    ).seedIfEmpty();

    final server = WebSocketSyncServer();
    final port = await server.start(port: 0);
    final engine = SyncServerEngine(
      db: serverDb,
      clock: clock,
      deviceId: 'srv',
      networkKey: 'cle-1234',
    );
    final subscription = engine.serve(server.connections);

    final connection = await const WebSocketSyncClient().connect(
      '127.0.0.1',
      port,
    );
    final session = SyncClientEngine(
      db: kitchenDb,
      clock: clock,
      deviceId: 'kds',
      networkKey: 'cle-1234',
    ).run(connection);

    await eventually(
      () async =>
          (await kitchenDb.select(kitchenDb.menuItems).get()).length ==
          (await serverDb.select(serverDb.menuItems).get()).length,
    );
    expect(engine.currentPeers.single.address, '127.0.0.1');

    await connection.close();
    final result = await session;
    expect(result.welcome?.serverDeviceId, 'srv');
    await subscription.cancel();
    await engine.stop();
    await server.stop();
  });
}
