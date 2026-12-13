// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/pos/data/order_tables.dart';

/// Transactions Mobile Money (demandes, confirmations, rapprochements).
///
/// Une transaction est toujours rattachée à un ticket ; le paiement
/// correspondant (`payments`) n'est créé qu'à l'encaissement.
@DataClassName('MobileMoneyTransactionRow')
class MobileMoneyTransactions extends Table with SyncColumns {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get operator => textEnum<MobileMoneyOperator>()();
  TextColumn get mode => textEnum<MobileMoneyMode>()();
  TextColumn get status => textEnum<MobileMoneyStatus>()();
  IntColumn get amountXaf => integer().check(amountXaf.isBiggerThanValue(0))();

  /// Numéro du client, E.164.
  TextColumn get phone => text().nullable()();
  TextColumn get providerReference => text().nullable()();
  TextColumn get failureReason => text().nullable()();
  TextColumn get paymentId => text().nullable().references(Payments, #id)();
  DateTimeColumn get resolvedAt => dateTime().nullable()();
}
