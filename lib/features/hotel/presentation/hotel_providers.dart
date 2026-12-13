import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/hotel/data/drift_hotel_repository.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:meta/meta.dart';

final hotelRepositoryProvider = FutureProvider<HotelRepository>((ref) async {
  return DriftHotelRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final roomTypesProvider = StreamProvider<List<RoomType>>((ref) async* {
  final repository = await ref.watch(hotelRepositoryProvider.future);
  yield* repository.watchRoomTypes();
});

final roomsProvider = StreamProvider<List<Room>>((ref) async* {
  final repository = await ref.watch(hotelRepositoryProvider.future);
  yield* repository.watchRooms();
});

/// Fenêtre de dates affichée (planning ou liste).
@immutable
class DateWindow {
  DateWindow(DateTime from, this.days) : from = StayPeriod.day(from);

  final DateTime from;
  final int days;

  DateTime get to => from.add(Duration(days: days));

  @override
  bool operator ==(Object other) =>
      other is DateWindow && other.from == from && other.days == days;

  @override
  int get hashCode => Object.hash(from, days);
}

/// Réservations qui bloquent une chambre dans la fenêtre.
final StreamProviderFamily<List<Reservation>, DateWindow> reservationsProvider =
    StreamProvider.family<List<Reservation>, DateWindow>((ref, window) async* {
      final repository = await ref.watch(hotelRepositoryProvider.future);
      yield* repository.watchReservations(from: window.from, to: window.to);
    });

final StreamProviderFamily<List<ReservationPayment>, String>
reservationPaymentsProvider =
    StreamProvider.family<List<ReservationPayment>, String>((ref, id) async* {
      final repository = await ref.watch(hotelRepositoryProvider.future);
      yield* repository.watchPayments(id);
    });

/// Premier jour affiché sur le planning (aujourd'hui par défaut).
final planningStartProvider = NotifierProvider<PlanningStart, DateTime>(
  PlanningStart.new,
);

class PlanningStart extends Notifier<DateTime> {
  @override
  DateTime build() => StayPeriod.day(ref.watch(clockProvider).now().toLocal());

  void shift(int days) => state = state.add(Duration(days: days));

  void today() => state = build();
}

/// Clients en séjour (choix de la chambre depuis la caisse).
final inHouseProvider = StreamProvider<List<Reservation>>((ref) async* {
  final repository = await ref.watch(hotelRepositoryProvider.future);
  yield* repository.watchInHouse();
});

final StreamProviderFamily<Folio?, String> folioProvider =
    StreamProvider.family<Folio?, String>((ref, id) async* {
      final repository = await ref.watch(hotelRepositoryProvider.future);
      yield* repository.watchFolio(id);
    });
