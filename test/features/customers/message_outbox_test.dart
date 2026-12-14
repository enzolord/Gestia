import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/data/message_outbox.dart';
import 'package:gestia/features/customers/data/mock_messaging_provider.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/messaging.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MessageOutbox outbox;
  late DriftCustomerRepository customers;
  late Customer awa;
  final clock = FixedClock(DateTime.utc(2026, 12, 13));

  setUp(() async {
    db = createTestDatabase();
    const ids = UuidV7Generator();
    customers = DriftCustomerRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse-1',
    );
    outbox = MessageOutbox(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse-1',
      maxAttempts: 2,
    );
    awa = await customers.create(fullName: 'Awa', phone: '699000001');
  });

  tearDown(() => db.close());

  Future<OutboundMessage> enqueue({
    MessagePurpose purpose = MessagePurpose.transactional,
  }) => outbox.enqueue(
    customerId: awa.id,
    channel: MessageChannel.whatsapp,
    purpose: purpose,
    body: ' Merci pour votre visite ',
  );

  test('refuse une offre sans consentement marketing', () async {
    await expectLater(
      enqueue(purpose: MessagePurpose.marketing),
      throwsA(isA<MessagingException>()),
    );
    await customers.setMarketingConsent(awa.id, consent: true);
    final m = await enqueue(purpose: MessagePurpose.marketing);
    expect(m.status, MessageStatus.queued);
  });

  test('met en file hors ligne puis envoie au retour du réseau', () async {
    final provider = MockMessagingProvider(online: false);
    final m = await enqueue();
    expect(m.phone, '+237699000001');
    expect(m.body, 'Merci pour votre visite');

    var report = await outbox.dispatch(provider);
    expect(report.sent, 0);
    expect(report.remaining, 1);
    expect(await outbox.watchPendingCount().first, 1);

    provider.online = true;
    report = await outbox.dispatch(provider);
    expect(report.sent, 1);
    expect(provider.deliveries.single.to, '+237699000001');
    expect(provider.deliveries.single.channel, MessageChannel.whatsapp);
    expect(await outbox.watchPendingCount().first, 0);
    final sent = (await outbox.watchForCustomer(awa.id).first).single;
    expect(sent.status, MessageStatus.sent);
    expect(sent.attempts, 2);
    expect(sent.sentAt, clock.now());
  });

  test('abandonne après le nombre maximal d’essais', () async {
    final provider = MockMessagingProvider(online: false);
    await enqueue();
    await outbox.dispatch(provider);
    final report = await outbox.dispatch(provider);
    expect(report.failed, 1);
    final m = (await outbox.watchForCustomer(awa.id).first).single;
    expect(m.status, MessageStatus.failed);
    expect(m.lastError, isNotNull);
  });

  test('les messages ne partent pas dans le journal de synchro', () async {
    await enqueue();
    final rows = await db.select(db.syncOutbox).get();
    expect(rows.where((r) => r.entityTable == 'outbound_messages'), isEmpty);
  });

  test('relance un message en échec, à l’unité ou en bloc', () async {
    final offline = MockMessagingProvider(online: false);
    final first = await enqueue();
    await enqueue();
    // Deux passages : le premier message est abandonné au 2e essai, le
    // second l'est à son tour.
    for (var i = 0; i < 4; i++) {
      await outbox.dispatch(offline);
    }
    expect(await outbox.watchFailedCount().first, 2);

    await outbox.retry(first.id);
    expect(await outbox.watchFailedCount().first, 1);
    expect(await outbox.watchPendingCount().first, 1);
    final online = MockMessagingProvider();
    expect((await outbox.dispatch(online)).sent, 1);

    expect(await outbox.retryAllFailed(), 1);
    expect((await outbox.dispatch(online)).sent, 1);
    expect(await outbox.watchFailedCount().first, 0);
    expect(online.deliveries, hasLength(2));
  });

  test('deux envois simultanés n’envoient pas deux fois', () async {
    await enqueue();
    final provider = MockMessagingProvider();
    final reports = await Future.wait([
      outbox.dispatch(provider),
      outbox.dispatch(provider),
    ]);
    expect(provider.deliveries, hasLength(1));
    expect(reports.first.sent, 1);
  });
}
