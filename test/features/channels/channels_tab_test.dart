import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/channels/presentation/channel_providers.dart';
import 'package:gestia/features/channels/presentation/channels_tab.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const type = RoomType(
    id: 't',
    name: 'Standard',
    nightlyRateXaf: 15000,
    capacity: 2,
  );
  const room = Room(id: 'r1', number: '101', roomType: type);

  Widget tab(List<ChannelFeed> feeds) => ProviderScope(
    overrides: [
      channelSyncRunnerProvider.overrideWith((ref) {}),
      roomsProvider.overrideWith((ref) => Stream.value(const [room])),
      channelFeedsProvider.overrideWith((ref) => Stream.value(feeds)),
    ],
    child: const MaterialApp(home: Scaffold(body: ChannelsTab())),
  );

  testWidgets('sans lien : invite à relier une chambre', (tester) async {
    await tester.pumpWidget(tab(const []));
    await tester.pumpAndSettle();
    expect(find.text('Aucun canal relié'), findsOneWidget);
    await tester.tap(find.text('Relier une chambre'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('channel-url')), findsOneWidget);
    expect(find.text('Booking.com'), findsOneWidget);
  });

  testWidgets('affiche l’état de synchronisation de chaque lien', (
    tester,
  ) async {
    await tester.pumpWidget(
      tab(const [
        ChannelFeed(
          id: 'f1',
          roomId: 'r1',
          roomNumber: '101',
          channel: ReservationSource.bookingCom,
          importUrl: 'https://admin.booking.com/ical/a.ics',
          exportToken: 'abcdefghijklmnopqrstuvwxyz234567',
          lastError: 'Pas de connexion Internet.',
          failureCount: 2,
        ),
        ChannelFeed(
          id: 'f2',
          roomId: 'r1',
          roomNumber: '101',
          channel: ReservationSource.expedia,
          importUrl: null,
          exportToken: 'abcdefghijklmnopqrstuvwxyz234568',
        ),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chambre 101 · Booking.com'), findsOneWidget);
    expect(find.text('Pas de connexion Internet.'), findsOneWidget);
    expect(find.text('Export seulement'), findsOneWidget);
  });
}
