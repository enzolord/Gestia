import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/housekeeping/data/drift_housekeeping_repository.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';

final housekeepingRepositoryProvider = FutureProvider<HousekeepingRepository>((
  ref,
) async {
  return DriftHousekeepingRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

/// Jour de travail du ménage : aujourd'hui (date locale), à minuit UTC.
final housekeepingDayProvider = Provider<DateTime>(
  (ref) => StayPeriod.day(ref.watch(clockProvider).now().toLocal()),
);

final roomBoardProvider = StreamProvider<List<RoomBoardEntry>>((ref) async* {
  final repository = await ref.watch(housekeepingRepositoryProvider.future);
  yield* repository.watchBoard(ref.watch(housekeepingDayProvider));
});

/// Tâches du jour : toutes (`null`) ou celles d'une femme de chambre et
/// celles attribuées à personne.
final StreamProviderFamily<List<HousekeepingTask>, String?>
housekeepingTasksProvider =
    StreamProvider.family<List<HousekeepingTask>, String?>((
      ref,
      staffId,
    ) async* {
      final repository = await ref.watch(housekeepingRepositoryProvider.future);
      yield* repository.watchTasks(
        ref.watch(housekeepingDayProvider),
        staffId: staffId,
      );
    });

/// Personnel à qui confier le ménage.
final housekeepersProvider = StreamProvider<List<StaffMemberRow>>((ref) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchWithRoles(StaffPermissions.housekeeping);
});

/// Responsables autorisés à mettre une chambre hors service.
final roomOutOfServiceStaffProvider = StreamProvider<List<StaffMemberRow>>((
  ref,
) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchWithRoles(StaffPermissions.roomOutOfService);
});

/// Femme de chambre qui utilise ce téléphone (choisie en haut de la liste
/// « Mes tâches », en attendant la connexion par code PIN).
final currentHousekeeperProvider =
    NotifierProvider<CurrentHousekeeper, String?>(CurrentHousekeeper.new);

class CurrentHousekeeper extends Notifier<String?> {
  @override
  String? build() => null;

  // Appelé depuis l'interface : un setter n'irait pas avec `ref.read`.
  // ignore: use_setters_to_change_properties
  void select(String? staffId) => state = staffId;
}
