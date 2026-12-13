// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/hotel/data/hotel_tables.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/pos/data/order_tables.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

/// Identité légale de l'établissement (v7), une seule ligne active
/// (`id` = `main`). Recopiée dans chaque facture au moment de l'émission.
@DataClassName('BusinessProfileRow')
class BusinessProfiles extends Table with SyncColumns {
  TextColumn get legalName => text().withLength(min: 1, max: 160)();
  TextColumn get tradeName => text().nullable()();

  /// Numéro d'identifiant unique (DGI), obligatoire pour facturer.
  TextColumn get niu => text().withLength(min: 1, max: 40)();
  TextColumn get rccm => text().nullable()();
  TextColumn get address => text().withLength(min: 1, max: 200)();
  TextColumn get city => text().withLength(min: 1, max: 80)();
  TextColumn get phone => text().nullable()();
  TextColumn get taxRegime => textEnum<TaxRegime>()();

  /// Centre des impôts de rattachement (facultatif).
  TextColumn get taxCenter => text().nullable()();
}

/// Factures (v7), en ajout seul : aucune modification ni suppression
/// (déclencheurs SQLite). Numérotation continue par série d'appareil.
///
/// Tout le contenu imprimé est figé dans `content` (JSON canonique) et
/// scellé par `contentHash`, chaîné à la facture précédente de la série.
@DataClassName('InvoiceRow')
class Invoices extends Table with SyncColumns {
  /// Série de l'appareil émetteur (ex. `FC1`).
  TextColumn get series => text()();
  IntColumn get sequence => integer().check(sequence.isBiggerThanValue(0))();

  /// Numéro imprimé, unique (ex. `FC1-000042`).
  TextColumn get number => text().unique()();

  /// Ticket facturé, ou `null` pour une facture de séjour (v13).
  TextColumn get orderId => text().nullable().references(Orders, #id)();

  /// Séjour facturé (v13) : hébergement et tickets mis sur la chambre.
  /// Exactement un de `orderId` et `reservationId` est renseigné.
  TextColumn get reservationId =>
      text().nullable().references(Reservations, #id)();
  DateTimeColumn get issuedAt => dateTime()();
  TextColumn get staffId => text().nullable()();
  IntColumn get totalExclTaxXaf => integer()();
  IntColumn get vatXaf => integer()();
  IntColumn get totalInclTaxXaf => integer()();

  /// Contenu complet de la facture (vendeur, client, lignes, paiements).
  TextColumn get content => text()();
  TextColumn get previousHash => text()();
  TextColumn get contentHash => text()();

  @override
  List<String> get customConstraints => [
    'CHECK ((order_id IS NULL) <> (reservation_id IS NULL))',
  ];
}

/// File de transmission à la plateforme de facturation électronique de la
/// DGI (v7). Propre à l'appareil émetteur, jamais synchronisée.
@DataClassName('EInvoiceSubmissionRow')
class EInvoiceSubmissions extends Table {
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get status => textEnum<EInvoiceStatus>()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get platformReference => text().nullable()();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {invoiceId};
}

/// Avoirs (v8), en ajout seul comme les factures : seul moyen de corriger
/// une facture scellée. Numérotation continue propre (`AC1-000001`),
/// contenu figé et chaîné à l'avoir précédent de la série.
@DataClassName('CreditNoteRow')
class CreditNotes extends Table with SyncColumns {
  TextColumn get series => text()();
  IntColumn get sequence => integer().check(sequence.isBiggerThanValue(0))();
  TextColumn get number => text().unique()();

  /// Facture corrigée.
  TextColumn get invoiceId => text().references(Invoices, #id)();
  TextColumn get orderId => text().references(Orders, #id)();
  DateTimeColumn get issuedAt => dateTime()();

  /// Responsable (propriétaire ou gérant) qui a autorisé l'avoir.
  TextColumn get authorizedBy => text()();
  TextColumn get reason => text().withLength(min: 1, max: 200)();

  /// Moyen de remboursement (espèces ou Mobile Money).
  TextColumn get refundMethod => textEnum<PaymentMethod>()();
  BoolColumn get restocked => boolean()();
  IntColumn get totalExclTaxXaf => integer()();
  IntColumn get vatXaf => integer()();
  IntColumn get totalInclTaxXaf =>
      integer().check(totalInclTaxXaf.isBiggerThanValue(0))();
  TextColumn get content => text()();
  TextColumn get previousHash => text()();
  TextColumn get contentHash => text()();
}
