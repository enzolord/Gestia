import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/domain/customer.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftCustomerRepository repository;
  final clock = FixedClock(DateTime.utc(2026, 12, 13));

  setUp(() {
    db = createTestDatabase();
    repository = DriftCustomerRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    );
  });

  tearDown(() => db.close());

  test('crée un client et l’inscrit au journal de synchro', () async {
    final customer = await repository.create(
      fullName: '  Awa Ngono ',
      phone: '+237690000000',
    );

    expect(customer.fullName, 'Awa Ngono');
    final pending = await OutboxRecorder(db, clock).pending();
    expect(pending, hasLength(1));
    expect(pending.single.entityId, customer.id);
    expect(pending.single.operation, SyncOperation.upsert);
    expect(pending.single.payload, contains('Awa Ngono'));
  });

  test('retrouve un client par son numéro', () async {
    await repository.create(fullName: 'Awa', phone: '+237690000000');
    final found = await repository.findByPhone('+237690000000');
    expect(found?.fullName, 'Awa');
    expect(await repository.findByPhone('+237600000000'), isNull);
  });

  test('diffuse la liste triée par nom', () async {
    await repository.create(fullName: 'Paul', phone: '699000001');
    await repository.create(fullName: 'Awa', phone: '699000002');
    final list = await repository.watchAll().first;
    expect(list.map((c) => c.fullName), ['Awa', 'Paul']);
  });

  test('marque les entrées synchronisées', () async {
    await repository.create(fullName: 'Awa', phone: '699000003');
    final outbox = OutboxRecorder(db, clock);
    final pending = await outbox.pending();
    await outbox.markSynced(pending.map((e) => e.seq));
    expect(await outbox.pending(), isEmpty);
  });

  test('normalise le numéro et refuse les doublons', () async {
    final c = await repository.create(fullName: 'Awa', phone: '6 99 12 34 56');
    expect(c.phone, '+237699123456');
    expect((await repository.findByPhone('00237 699-12-34-56'))?.id, c.id);
    await expectLater(
      repository.create(fullName: 'Autre', phone: '+237 699123456'),
      throwsA(isA<CustomerException>()),
    );
    await expectLater(
      repository.create(fullName: 'Faux', phone: '12345'),
      throwsA(isA<CustomerException>()),
    );
  });

  test('recherche par nom ou par chiffres du numéro', () async {
    await repository.create(fullName: 'Awa Ngono', phone: '699000001');
    await repository.create(fullName: 'Paul Biya', phone: '677000002');
    expect(
      (await repository.watchAll(query: 'ngo').first).map((c) => c.fullName),
      ['Awa Ngono'],
    );
    expect(
      (await repository.watchAll(query: '677 00').first).map((c) => c.fullName),
      ['Paul Biya'],
    );
  });

  test('modifie un client et trace le consentement', () async {
    final c = await repository.create(fullName: 'Awa', phone: '699000001');
    expect(c.marketingConsent, isFalse);
    expect(c.consentUpdatedAt, isNull);

    await repository.update(
      c.id,
      fullName: 'Awa N.',
      phone: '699000009',
      notes: 'Sans piment',
    );
    await repository.setMarketingConsent(c.id, consent: true);
    final updated = (await repository.findById(c.id))!;
    expect(updated.fullName, 'Awa N.');
    expect(updated.phone, '+237699000009');
    expect(updated.notes, 'Sans piment');
    expect(updated.marketingConsent, isTrue);
    expect(updated.consentUpdatedAt, clock.now());
  });
}
