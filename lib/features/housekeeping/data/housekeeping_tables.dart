import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/hotel/data/hotel_tables.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/staff/data/staff_tables.dart';

/// État de ménage enregistré d'une chambre (v10) : une ligne par chambre,
/// identifiant = celui de la chambre, dernier écrit gagne à la synchro.
/// Sans ligne, la chambre est prête ; un départ postérieur au dernier
/// changement la rend sale (voir `effectiveRoomStatus`).
@DataClassName('RoomStatusRow')
class RoomStatuses extends Table with SyncColumns {
  TextColumn get roomId => text().references(Rooms, #id)();
  TextColumn get status => textEnum<RoomStatus>()();

  /// Motif de la mise hors service.
  TextColumn get reason => text().nullable()();
  TextColumn get changedByStaffId =>
      text().nullable().references(StaffMembers, #id)();
}

/// Tâches de ménage (v10), une par chambre et par jour de travail.
@DataClassName('HousekeepingTaskRow')
class HousekeepingTasks extends Table with SyncColumns {
  TextColumn get roomId => text().references(Rooms, #id)();

  /// Jour de travail, à minuit UTC.
  DateTimeColumn get day => dateTime()();
  TextColumn get kind => textEnum<HousekeepingTaskKind>()();
  TextColumn get status => textEnum<HousekeepingTaskStatus>()();
  TextColumn get assignedStaffId =>
      text().nullable().references(StaffMembers, #id)();
  TextColumn get notes => text().nullable()();
  DateTimeColumn get startedAt => dateTime().nullable()();
  DateTimeColumn get finishedAt => dateTime().nullable()();
}
