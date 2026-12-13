import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/channels/domain/ical.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';

void main() {
  DateTime d(int day) => DateTime.utc(2026, 12, day);

  const bookingFeed =
      'BEGIN:VCALENDAR\r\n'
      'VERSION:2.0\r\n'
      'PRODID:-//Booking.com//NONSGML//EN\r\n'
      'BEGIN:VEVENT\r\n'
      'UID:1418fb94e984-0f2a4e1c@booking.com\r\n'
      'DTSTART;VALUE=DATE:20261220\r\n'
      'DTEND;VALUE=DATE:20261223\r\n'
      'SUMMARY:CLOSED - Not available\r\n'
      'END:VEVENT\r\n'
      'BEGIN:VEVENT\r\n'
      'UID:annule@booking.com\r\n'
      'DTSTART;VALUE=DATE:20261224\r\n'
      'DTEND;VALUE=DATE:20261225\r\n'
      'STATUS:CANCELLED\r\n'
      'END:VEVENT\r\n'
      'BEGIN:VEVENT\r\n'
      'UID:long-uid-qui-continue\r\n'
      ' -sur-deux-lignes\r\n'
      'DTSTART:20261226T140000Z\r\n'
      'SUMMARY:Awa Ngono\\, 2 adultes\r\n'
      'END:VEVENT\r\n'
      'END:VCALENDAR\r\n';

  group('Ical.parse', () {
    test('lit les séjours, ignore les annulés, recolle les lignes', () {
      final events = Ical.parse(bookingFeed);
      expect(events, hasLength(2));
      expect(events.first.uid, '1418fb94e984-0f2a4e1c@booking.com');
      expect(events.first.stay, StayPeriod(d(20), d(23)));
      expect(events.last.uid, 'long-uid-qui-continue-sur-deux-lignes');
      // Sans DTEND : une nuit.
      expect(events.last.stay, StayPeriod(d(26), d(27)));
      expect(events.last.summary, 'Awa Ngono, 2 adultes');
    });

    test('refuse une page qui n’est pas un calendrier', () {
      expect(
        () => Ical.parse('<html>Connexion</html>'),
        throwsA(isA<IcalFormatException>()),
      );
    });

    test('relit ce qu’il écrit, lignes repliées à 75 octets', () {
      final events = [
        IcalEvent(
          uid: 'a@gestia',
          stay: StayPeriod(d(20), d(22)),
          summary: 'Indisponible',
        ),
        IcalEvent(
          uid: 'b@gestia',
          stay: StayPeriod(d(22), d(23)),
          summary: 'Séjour très long ${'é' * 60}',
        ),
      ];
      final ics = Ical.write(
        productId: '-//Gestia//FR',
        calendarName: 'Chambre 101',
        events: events,
        stamp: DateTime.utc(2026, 12, 13, 9, 5),
      );
      expect(ics, contains('DTSTART;VALUE=DATE:20261220\r\n'));
      expect(ics, contains('DTSTAMP:20261213T090500Z'));
      for (final line in ics.split('\r\n')) {
        expect(line.codeUnits.length, lessThanOrEqualTo(75 * 2));
      }
      expect(Ical.parse(ics), events);
    });
  });

  group('ChannelSyncPlanner', () {
    ImportedBooking booked(
      String uid,
      int from,
      int to, {
      ReservationStatus status = ReservationStatus.confirmed,
    }) => ImportedBooking(
      externalUid: uid,
      reservationId: 'r-$uid',
      stay: StayPeriod(d(from), d(to)),
      status: status,
    );

    IcalEvent event(String uid, int from, int to) =>
        IcalEvent(uid: uid, stay: StayPeriod(d(from), d(to)));

    test('crée, déplace et annule selon le calendrier du canal', () {
      final actions = ChannelSyncPlanner.plan(
        today: d(15),
        events: [
          event('nouveau', 20, 22),
          event('deplace', 18, 21),
          event('inchange', 16, 17),
          event('passe', 10, 12),
        ],
        imported: [
          booked('deplace', 18, 20),
          booked('inchange', 16, 17),
          booked('disparu', 25, 27),
          booked('parti-du-flux', 12, 14, status: ReservationStatus.checkedOut),
          booked('en-sejour', 14, 16, status: ReservationStatus.checkedIn),
        ],
      );
      expect(actions, hasLength(3));
      expect((actions[0] as CreateBooking).event.uid, 'nouveau');
      expect((actions[1] as MoveBooking).event.stay, StayPeriod(d(18), d(21)));
      expect((actions[2] as CancelBooking).booking.externalUid, 'disparu');
    });

    test('attente croissante après échec, plafonnée', () {
      expect(ChannelSyncSchedule.retryDelay(1), const Duration(minutes: 2));
      expect(ChannelSyncSchedule.retryDelay(3), const Duration(minutes: 8));
      expect(ChannelSyncSchedule.retryDelay(20), const Duration(hours: 2));
    });
  });
}
