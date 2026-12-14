import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/hotel/presentation/hotel_page.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:gestia/features/hotel/presentation/widgets/folio_sheet.dart';
import 'package:gestia/features/invoicing/presentation/invoicing_providers.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const type = RoomType(
    id: 't',
    name: 'Standard',
    nightlyRateXaf: 15000,
    capacity: 2,
  );
  const room = Room(id: 'r1', number: '101', roomType: type);
  final awa = Reservation(
    id: 'a',
    reference: 'RC1-0001',
    roomId: 'r1',
    roomNumber: '101',
    guestName: 'Awa Ngono',
    stay: StayPeriod(DateTime.utc(2026, 12, 13), DateTime.utc(2026, 12, 15)),
    adults: 1,
    status: ReservationStatus.confirmed,
    source: ReservationSource.phone,
    nightlyRateXaf: 15000,
    paidXaf: 10000,
    createdAt: DateTime.utc(2026, 12),
  );

  Widget page({
    List<Room> rooms = const [],
    List<Reservation> list = const [],
    String at = '/',
  }) => ProviderScope(
    overrides: [
      clockProvider.overrideWithValue(
        FixedClock(DateTime.utc(2026, 12, 13, 12)),
      ),
      roomsProvider.overrideWith((ref) => Stream.value(rooms)),
      roomTypesProvider.overrideWith((ref) => Stream.value(const [type])),
      reservationsProvider.overrideWith((ref, _) => Stream.value(list)),
      reservationPaymentsProvider.overrideWith(
        (ref, _) => Stream.value(const []),
      ),
    ],
    child: MaterialApp.router(
      routerConfig: GoRouter(
        initialLocation: at,
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: PlanningTab()),
          ),
          GoRoute(
            path: '/reservations',
            builder: (_, _) => const Scaffold(body: ReservationsTab()),
          ),
          GoRoute(
            path: HotelRoomsPage.path,
            builder: (_, _) => const Scaffold(body: HotelRoomsPage()),
          ),
        ],
      ),
    ),
  );

  testWidgets('sans chambre : invite à configurer le parc', (tester) async {
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Aucune chambre pour le moment.'), findsOneWidget);
    await tester.tap(find.text('Configurer les chambres'));
    await tester.pumpAndSettle();
    expect(find.text('Types et tarifs'), findsOneWidget);
    expect(find.textContaining('15 000 FCFA / nuit'), findsOneWidget);
  });

  testWidgets('planning : séjour affiché, occupation calculée', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(page(rooms: const [room], list: [awa]));
    await tester.pumpAndSettle();
    expect(find.text('101'), findsOneWidget);
    expect(find.text('Awa Ngono'), findsOneWidget);
    // 2 nuits occupées sur 14.
    expect(find.text('Occupation sur 14 nuits : 14 %'), findsOneWidget);
    await tester.tap(find.text('Awa Ngono'));
    await tester.pumpAndSettle();
    expect(find.text('Awa Ngono · chambre 101'), findsOneWidget);
    expect(find.text('Reste à payer'), findsOneWidget);
    expect(find.text('30 000 FCFA'), findsNWidgets(2));
  });

  testWidgets('liste des réservations avec reste à payer', (tester) async {
    await tester.pumpWidget(
      page(rooms: const [room], list: [awa], at: '/reservations'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Reste 20 000 FCFA'), findsOneWidget);
    expect(find.textContaining('13 déc. → 15 déc. (2 nuits)'), findsOneWidget);
  });

  testWidgets('note du séjour : départ bloqué tant qu’il reste à payer', (
    tester,
  ) async {
    final inHouse = Reservation(
      id: 'a',
      reference: 'RC1-0001',
      roomId: 'r1',
      roomNumber: '101',
      guestName: 'Awa Ngono',
      stay: awa.stay,
      adults: 1,
      status: ReservationStatus.checkedIn,
      source: ReservationSource.phone,
      nightlyRateXaf: 15000,
      createdAt: DateTime.utc(2026, 12),
    );
    final folio = Folio(
      reservation: inHouse,
      charges: [
        FolioCharge(
          label: 'Hébergement',
          amountXaf: 30000,
          date: DateTime.utc(2026, 12, 13),
        ),
        FolioCharge(
          label: 'Ticket C1-0004',
          amountXaf: 6500,
          date: DateTime.utc(2026, 12, 13),
          orderId: 'o1',
        ),
      ],
      payments: [
        ReservationPayment(
          id: 'p',
          method: PaymentMethod.cash,
          amountXaf: 10000,
          createdAt: DateTime.utc(2026, 12, 13),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          folioProvider.overrideWith((ref, _) => Stream.value(folio)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: FolioSheet(reservationId: 'a')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ticket C1-0004'), findsOneWidget);
    expect(find.text('36 500 FCFA'), findsOneWidget);
    expect(find.text('26 500 FCFA'), findsOneWidget);
    final depart = tester.widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text('Départ'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(depart.onPressed, isNull);
  });

  testWidgets('client parti : la note propose la facture du séjour', (
    tester,
  ) async {
    final folio = Folio(
      reservation: Reservation(
        id: 'a',
        reference: 'RC1-0001',
        roomId: 'r1',
        roomNumber: '101',
        guestName: 'Awa Ngono',
        stay: awa.stay,
        adults: 1,
        status: ReservationStatus.checkedOut,
        source: ReservationSource.phone,
        nightlyRateXaf: 15000,
        paidXaf: 30000,
        createdAt: DateTime.utc(2026, 12),
      ),
      charges: [
        FolioCharge(
          label: 'Hébergement',
          amountXaf: 30000,
          date: DateTime.utc(2026, 12, 13),
        ),
      ],
      payments: [
        ReservationPayment(
          id: 'p',
          method: PaymentMethod.cash,
          amountXaf: 30000,
          createdAt: DateTime.utc(2026, 12, 13),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          folioProvider.overrideWith((ref, _) => Stream.value(folio)),
          stayInvoiceProvider.overrideWith((ref, _) => Stream.value(null)),
        ],
        child: const MaterialApp(
          home: Scaffold(body: FolioSheet(reservationId: 'a')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stay-invoice-issue')), findsOneWidget);
    expect(find.text('Départ'), findsNothing);
  });
}
