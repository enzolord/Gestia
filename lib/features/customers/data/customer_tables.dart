import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';

@DataClassName('CustomerRow')
class Customers extends Table with SyncColumns {
  TextColumn get fullName => text().withLength(min: 1, max: 120)();

  /// Numéro au format E.164 (ex. +2376XXXXXXXX), clé de recherche principale.
  TextColumn get phone => text().nullable()();
  TextColumn get notes => text().nullable()();
  IntColumn get loyaltyPoints => integer().withDefault(const Constant(0))();
}
