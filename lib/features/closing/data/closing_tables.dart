// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';

/// Rapports Z de clôture (v8), en ajout seul : une clôture ne se modifie ni
/// ne se supprime (déclencheurs SQLite). Série par appareil (`ZC1`),
/// numérotation continue, contenu figé et chaîné au Z précédent.
@DataClassName('ZReportRow')
class ZReports extends Table with SyncColumns {
  TextColumn get series => text()();
  IntColumn get sequence => integer().check(sequence.isBiggerThanValue(0))();

  /// Numéro imprimé, unique (ex. `ZC1-000012`).
  TextColumn get number => text().unique()();

  /// Début de la période : clôture précédente de la série (`null` pour la
  /// première).
  DateTimeColumn get periodStart => dateTime().nullable()();
  DateTimeColumn get closedAt => dateTime()();
  TextColumn get closedBy => text()();
  IntColumn get netSalesXaf => integer()();
  IntColumn get expectedCashXaf => integer()();
  IntColumn get countedCashXaf => integer()();

  /// Grand total perpétuel : cumul des ventes nettes depuis la première
  /// clôture de la série.
  IntColumn get grandTotalXaf => integer()();
  TextColumn get content => text()();
  TextColumn get previousHash => text()();
  TextColumn get contentHash => text()();
}

/// Tickets et avoirs couverts par un rapport Z (v8). Une pièce n'appartient
/// qu'à une clôture ; une fois liée, elle devient inaltérable (déclencheurs
/// sur `orders`, `order_lines` et `payments`).
@DataClassName('ZReportItemRow')
class ZReportItems extends Table {
  TextColumn get zReportId => text().references(ZReports, #id)();

  /// `orders`, `credit_notes` ou `reservation_payments` (v13).
  TextColumn get entityTable => text()();
  TextColumn get entityId => text()();

  @override
  Set<Column<Object>> get primaryKey => {entityTable, entityId};
}
