import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/channels/data/channel_sync_service.dart';
import 'package:gestia/features/channels/data/drift_channel_repository.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:http/http.dart' as http;

import '../../helpers/test_database.dart';

class _FakeFetcher implements IcalFetcher {
  String? body;
  Exception? error;

  @override
  Future<String> fetch(Uri url) async {
    if (error case final e?) throw e;
    return body!;
  }
}

String _calendar(List<(String, String, String)> events) => [
  'BEGIN:VCALENDAR',
  'VERSION:2.0',
  for (final (uid, from, to) in events) ...[
    'BEGIN:VEVENT',
    'UID:$uid',
    'DTSTART;VALUE=DATE:$from',
    'DTEND;VALUE=DATE:$to',
    'SUMMARY:CLOSED - Not available',
    'END:VEVENT',
  ],
  'END:VCALENDAR',
].join('\r\n');

void main() {
  late AppDatabase db;
  late DriftHotelRepository hotel;
  late DriftChannelRepository channels;
  late ChannelSyncService service;
  late _FakeFetcher fetcher;
  late InMemoryCalendarPublisher publisher;
  late Room room;
  final clock = FixedClock(DateTime.utc(2026, 12, 13, 10));
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  setUp(() async {
    db = createTestDatabase();
    hotel = DriftHotelRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
    );
    channels = DriftChannelRepository(
      db: db,
      ids: const UuidV7Generator(),
      clock: clock,
      deviceId: 'caisse-1',
      hotel: hotel,
    );
    fetcher = _FakeFetcher();
    publisher = InMemoryCalendarPublisher();
    service = ChannelSyncService(
      repository: channels,
      fetcher: fetcher,
      publisher: publisher,
      clock: clock,
    );
    final type = await hotel.saveRoomType(
      name: 'Standard',
      nightlyRateXaf: 25000,
      capacity: 2,
    );
    room = await hotel.saveRoom(number: '101', roomTypeId: type.id);
  });

  tearDown(() => db.close());

  Future<List<Reservation>> planning() => hotel
      .watchReservations(from: d(1), to: d(31), includeInactive: true)
      .first;

  test('importe, déplace puis annule les réservations du canal', () async {
    final feed = await channels.saveFeed(
      roomId: room.id,
      channel: ReservationSource.bookingCom,
      importUrl: 'webcal://admin.booking.com/hotel/ical/abc.ics',
    );
    expect(feed.importUrl, startsWith('https://'));

    fetcher.body = _calendar([('bk-1', '20261220', '20261222')]);
    var outcome = (await service.syncDue())[feed.id]!;
    expect(outcome.created, 1);
    var list = await planning();
    expect(list.single.source, ReservationSource.bookingCom);
    expect(list.single.guestName, 'Client Booking.com');
    expect(list.single.nightlyRateXaf, 25000);

    // Pas encore dû : rien ne se passe.
    expect(await service.syncDue(), isEmpty);

    fetcher.body = _calendar([('bk-1', '20261221', '20261224')]);
    outcome = (await service.syncDue(force: true))[feed.id]!;
    expect(outcome.moved, 1);
    list = await planning();
    expect(list.single.stay, StayPeriod(d(21), d(24)));

    // Relance sans changement : aucun doublon.
    outcome = (await service.syncDue(force: true))[feed.id]!;
    expect(outcome.created + outcome.moved, 0);

    fetcher.body = _calendar([]);
    outcome = (await service.syncDue(force: true))[feed.id]!;
    expect(outcome.cancelled, 1);
    list = await planning();
    expect(list.single.status, ReservationStatus.cancelled);
  });

  test('exporte les nuits prises, sauf celles venues du canal', () async {
    final feed = await channels.saveFeed(
      roomId: room.id,
      channel: ReservationSource.bookingCom,
      importUrl: 'https://admin.booking.com/ical/abc.ics',
    );
    fetcher.body = _calendar([('bk-1', '20261220', '20261222')]);
    await service.syncDue();
    await hotel.createReservation(
      ReservationDraft(
        roomId: room.id,
        guestName: 'Paul Etoa',
        stay: StayPeriod(d(14), d(16)),
      ),
    );
    final ics = await channels.exportCalendar(feed.id);
    expect(ics, contains('DTSTART;VALUE=DATE:20261214'));
    expect(ics, isNot(contains('20261220')));
    expect(ics, isNot(contains('Paul')));
    await service.syncDue(force: true);
    expect(publisher.calendars[feed.exportToken], contains('20261214'));
  });

  test('hors ligne : échec noté et nouvelle tentative plus tard', () async {
    final feed = await channels.saveFeed(
      roomId: room.id,
      channel: ReservationSource.expedia,
      importUrl: 'https://www.expedia.com/ical/abc.ics',
    );
    fetcher.error = http.ClientException('Failed host lookup');
    await service.syncDue();
    var saved = (await channels.feeds()).single;
    expect(saved.lastError, 'Pas de connexion Internet.');
    expect(saved.failureCount, 1);
    expect(saved.nextAttemptAt, clock.now().add(const Duration(minutes: 2)));
    await service.syncDue();
    expect((await channels.feeds()).single.failureCount, 1);

    fetcher
      ..error = null
      ..body = _calendar([]);
    await service.syncDue(force: true);
    saved = (await channels.feeds()).single;
    expect(saved.lastError, isNull);
    expect(saved.failureCount, 0);
    expect(saved.lastSyncAt, clock.now());
    expect(feed.id, saved.id);
  });

  test(
    'conflit avec une réservation existante : signalé, pas écrasé',
    () async {
      await hotel.createReservation(
        ReservationDraft(
          roomId: room.id,
          guestName: 'Paul Etoa',
          stay: StayPeriod(d(20), d(21)),
        ),
      );
      final feed = await channels.saveFeed(
        roomId: room.id,
        channel: ReservationSource.bookingCom,
        importUrl: 'https://admin.booking.com/ical/abc.ics',
      );
      fetcher.body = _calendar([('bk-1', '20261220', '20261222')]);
      final outcome = (await service.syncDue())[feed.id]!;
      expect(outcome.conflicts, hasLength(1));
      final saved = (await channels.feeds()).single;
      expect(saved.lastError, startsWith('Conflit'));
      expect(saved.failureCount, 0);
      expect((await planning()).single.guestName, 'Paul Etoa');
    },
  );

  test('refuse un lien qui n’est pas en https', () async {
    expect(
      () => channels.saveFeed(
        roomId: room.id,
        channel: ReservationSource.bookingCom,
        importUrl: 'ftp://exemple',
      ),
      throwsA(isA<HotelException>()),
    );
  });
}
