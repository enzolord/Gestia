import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/transport/local_transport.dart';
import 'package:gestia/features/network/network_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/staff_session.dart';
import '../../helpers/test_database.dart';

class _FakeServer implements LocalSyncServer {
  bool started = false;

  @override
  Stream<SyncConnection> get connections => const Stream.empty();

  @override
  Future<int> start({int port = GestiaService.defaultPort}) async {
    started = true;
    return port;
  }

  @override
  Future<void> stop() async => started = false;
}

class _FakeDiscovery implements LocalServiceDiscovery {
  GestiaService? advertised;

  @override
  Future<void> advertise(GestiaService service) async => advertised = service;

  @override
  Stream<GestiaService> discover() => const Stream.empty();

  @override
  Future<void> stop() async {}
}

class _FakeTransport implements LocalTransport {
  final server = _FakeServer();
  final discovery = _FakeDiscovery();

  @override
  bool get isSupported => true;

  @override
  LocalSyncServer createServer() => server;

  @override
  LocalSyncClient createClient() => throw UnimplementedError();

  @override
  LocalServiceDiscovery createDiscovery() => discovery;
}

void main() {
  late AppDatabase db;
  late StaffMemberRow owner;
  late _FakeTransport transport;

  setUp(() async {
    db = createTestDatabase();
    owner = await createTestOwner(db);
    transport = _FakeTransport();
  });
  tearDown(() => db.close());

  testWidgets('configure la caisse principale comme serveur', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          signedInAs(owner),
          localTransportProvider.overrideWithValue(transport),
        ],
        child: const GestiaApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('Hors ligne'));
    await tester.pumpAndSettle();
    expect(find.text('Réseau local'), findsOneWidget);

    await tester.tap(find.text('Caisse principale (serveur)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer et appliquer'));
    await tester.pumpAndSettle();
    expect(find.text('Au moins 4 caractères.'), findsOneWidget);
    expect(transport.server.started, isFalse);

    await tester.enterText(find.byType(TextFormField), 'resto-2026');
    await tester.tap(find.text('Enregistrer et appliquer'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(transport.server.started, isTrue);
    expect(transport.discovery.advertised?.port, GestiaService.defaultPort);
    expect(find.text('Caisse serveur active'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text('Caisse serveur · aucun appareil connecté'),
      findsOneWidget,
    );

    final saved = await tester.runAsync(
      () => db.select(db.localSettings).get(),
    );
    final settings = {for (final s in saved!) s.key: s.value};
    expect(settings[NetworkController.roleKey], 'server');
    expect(settings[NetworkController.keyKey], 'resto-2026');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
