// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/pos/data/order_tables.dart';

@DataClassName('CustomerRow')
class Customers extends Table with SyncColumns {
  TextColumn get fullName => text().withLength(min: 1, max: 120)();

  /// Numéro au format E.164 (ex. +2376XXXXXXXX), clé de recherche principale.
  TextColumn get phone => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// Obsolète depuis v6 : le solde se calcule à partir de
  /// `loyalty_transactions` (repris par la migration). Conservé pour ne
  /// rien détruire ; n'est plus écrit.
  IntColumn get loyaltyPoints => integer().withDefault(const Constant(0))();

  /// Accord explicite du client pour recevoir des messages promotionnels
  /// (v6). Sans lui, seuls les messages liés à ses achats sont envoyés.
  BoolColumn get marketingConsent =>
      boolean().withDefault(const Constant(false))();

  /// Date du dernier changement de consentement (preuve, v6).
  DateTimeColumn get consentUpdatedAt => dateTime().nullable()();
}

/// Journal des points de fidélité, en ajout seul (v6) : le solde est la
/// somme des `points`. Pas de compteur partagé, donc pas de conflit de
/// synchronisation entre caisses.
@DataClassName('LoyaltyTransactionRow')
class LoyaltyTransactions extends Table with SyncColumns {
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get orderId => text().nullable().references(Orders, #id)();
  TextColumn get kind => textEnum<LoyaltyKind>()();

  /// Points gagnés (> 0) ou utilisés (< 0).
  IntColumn get points => integer().check(points.equals(0).not())();
  TextColumn get note => text().nullable()();
}

/// File d'attente des SMS / WhatsApp (v6). Propre à l'appareil qui les a
/// créés (jamais synchronisée, pour ne pas envoyer deux fois) ; vidée dès
/// que le fournisseur est joignable.
@DataClassName('OutboundMessageRow')
class OutboundMessages extends Table with SyncColumns {
  TextColumn get customerId => text().references(Customers, #id)();
  TextColumn get channel => textEnum<MessageChannel>()();
  TextColumn get purpose => textEnum<MessagePurpose>()();

  /// Numéro copié à la création (E.164).
  TextColumn get phone => text()();
  TextColumn get body => text().withLength(min: 1, max: 1000)();
  TextColumn get status => textEnum<MessageStatus>().withDefault(
    Constant(MessageStatus.queued.name),
  )();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  TextColumn get providerMessageId => text().nullable()();
  DateTimeColumn get sentAt => dateTime().nullable()();
}
