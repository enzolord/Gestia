import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/kitchen/data/drift_kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';

final kitchenRepositoryProvider = Provider<KitchenRepository>(
  (ref) => DriftKitchenRepository(
    db: ref.watch(databaseProvider),
    clock: ref.watch(clockProvider),
  ),
);

final kitchenTicketsProvider = StreamProvider<List<KitchenTicket>>(
  (ref) => ref.watch(kitchenRepositoryProvider).watchTickets(),
);

/// Heure courante, rafraîchie toutes les 30 s pour les chronos des bons.
final kitchenNowProvider = StreamProvider<DateTime>((ref) async* {
  final clock = ref.watch(clockProvider);
  yield clock.now();
  yield* Stream<DateTime>.periodic(
    const Duration(seconds: 30),
    (_) => clock.now(),
  );
});

/// Filtre de l'écran (`null` : tous les bons).
final kitchenFilterProvider = NotifierProvider<KitchenFilter, KitchenStatus?>(
  KitchenFilter.new,
);

class KitchenFilter extends Notifier<KitchenStatus?> {
  @override
  KitchenStatus? build() => null;

  // Lecture via `ref.watch(kitchenFilterProvider)`, pas de getter.
  // ignore: avoid_setters_without_getters
  set current(KitchenStatus? status) => state = status;
}
