import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

/// Membres du personnel. Le code PIN n'est jamais stocké en clair.
@DataClassName('StaffMemberRow')
class StaffMembers extends Table with SyncColumns {
  TextColumn get displayName => text().withLength(min: 1, max: 80)();
  TextColumn get role => textEnum<StaffRole>()();
  TextColumn get pinHash => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
}
