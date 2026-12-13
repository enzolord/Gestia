import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_action.dart';
import 'package:gestia/features/audit/domain/audit_chain.dart';
import 'package:gestia/features/audit/domain/sealed_series.dart';
import 'package:gestia/features/customers/data/loyalty_ledger.dart';
import 'package:gestia/features/inventory/data/stock_ledger.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/credit_note_document.dart';
import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:meta/meta.dart';

/// Avoir émis et son contenu figé.
@immutable
class IssuedCreditNote {
  const IssuedCreditNote({required this.row, required this.document});

  final CreditNoteRow row;
  final CreditNoteDocument document;
}

/// Avoirs : seul moyen de corriger une facture scellée.
///
/// Numérotation continue par série d'appareil (`AC1-000001`), contenu figé
/// et chaîné, remboursement en espèces ou Mobile Money, retour en stock et
/// reprise des points de fidélité au choix, trace dans le journal d'audit.
/// Réservé au propriétaire et au gérant.
class DriftCreditNoteRepository {
  DriftCreditNoteRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  /// Moyens de remboursement acceptés.
  static const List<PaymentMethod> refundMethods = [
    PaymentMethod.cash,
    PaymentMethod.orangeMoney,
    PaymentMethod.mtnMobileMoney,
  ];

  static const _numberDigits = 6;

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  late final _audit = AuditLog(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final _stock = StockLedger(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final _loyalty = LoyaltyLedger(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  late final _staff = StaffDirectory(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  static CreditNoteDocument documentOf(CreditNoteRow row) =>
      CreditNoteDocument.fromJson(
        (jsonDecode(row.content) as Map).cast<String, Object?>(),
      );

  Stream<List<IssuedCreditNote>> watchCreditNotes({int limit = 100}) =>
      (_db.select(_db.creditNotes)
            ..orderBy([(c) => OrderingTerm.desc(c.issuedAt)])
            ..limit(limit))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                IssuedCreditNote(row: r, document: documentOf(r)),
            ],
          );

  /// Avoirs déjà émis sur une facture, du plus ancien au plus récent.
  Future<List<CreditNoteRow>> forInvoice(String invoiceId) =>
      (_db.select(_db.creditNotes)
            ..where((c) => c.invoiceId.equals(invoiceId))
            ..orderBy([(c) => OrderingTerm.asc(c.sequence)]))
          .get();

  /// Quantités encore remboursables par ligne de la facture.
  Future<Map<int, int>> remainingQuantities(String invoiceId) async {
    final invoice = await _invoice(invoiceId);
    final previous = await forInvoice(invoiceId);
    return remainingCreditableQuantities(
      DriftInvoiceRepository.documentOf(invoice),
      previous.map(documentOf),
    );
  }

  /// Émet un avoir sur [invoiceId] pour les [quantities] demandées
  /// (position de ligne de facture -> quantité reprise).
  ///
  /// [authorizedBy] : propriétaire ou gérant actif. [restock] remet en stock
  /// les ingrédients des fiches techniques. Les points de fidélité gagnés
  /// sur le montant remboursé sont repris.
  Future<CreditNoteRow> issue({
    required String invoiceId,
    required Map<int, int> quantities,
    required String reason,
    required PaymentMethod refundMethod,
    required String authorizedBy,
    bool restock = false,
  }) {
    return _db.transaction(() async {
      final authorizer = await _staff.require(
        authorizedBy,
        StaffPermissions.creditNote,
        action: 'Émettre un avoir',
      );
      final motive = reason.trim();
      if (motive.isEmpty) {
        throw const InvoicingException('Indiquez le motif de l’avoir.');
      }
      if (!refundMethods.contains(refundMethod)) {
        throw const InvoicingException(
          'Remboursement possible en espèces ou Mobile Money uniquement.',
        );
      }
      final invoiceRow = await _invoice(invoiceId);
      final orderId = invoiceRow.orderId;
      if (orderId == null) {
        throw const InvoicingException(
          'Facture de séjour : l’avoir n’est pas encore disponible pour '
          'l’hébergement.',
        );
      }
      final invoice = DriftInvoiceRepository.documentOf(invoiceRow);
      final previous = (await forInvoice(invoiceId)).map(documentOf).toList();
      final remaining = remainingCreditableQuantities(invoice, previous);

      final lines = <CreditNoteLine>[];
      for (final MapEntry(key: index, value: quantity)
          in quantities.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key))) {
        if (quantity == 0) continue;
        final available = remaining[index];
        if (available == null || quantity < 0 || quantity > available) {
          throw InvoicingException(
            available == null
                ? 'Ligne de facture inconnue.'
                : 'Au plus $available × ${invoice.lines[index].name} '
                      'remboursable(s).',
          );
        }
        final source = invoice.lines[index];
        lines.add(
          CreditNoteLine(
            invoiceLineIndex: index,
            name: source.name,
            quantity: quantity,
            unitPriceXaf: source.unitPriceXaf,
          ),
        );
      }
      if (lines.isEmpty) {
        throw const InvoicingException('Choisissez au moins un article.');
      }
      final total = lines.fold(0, (s, l) => s + l.totalXaf);
      final refundable =
          await _paidInMoney(orderId) -
          previous.fold(0, (s, n) => s + n.tax.inclTaxXaf);
      if (total > refundable) {
        throw InvoicingException(
          'Remboursement limité à $refundable FCFA (montant payé en argent, '
          'avoirs précédents déduits).',
        );
      }

      final series = await _series();
      final last =
          await (_db.select(_db.creditNotes)
                ..where((c) => c.series.equals(series))
                ..orderBy([(c) => OrderingTerm.desc(c.sequence)])
                ..limit(1))
              .getSingleOrNull();
      final sequence = (last?.sequence ?? 0) + 1;
      final number =
          '$series-${sequence.toString().padLeft(_numberDigits, '0')}';
      final now = _clock.now();
      final document = CreditNoteDocument(
        number: number,
        issuedAt: now,
        invoiceNumber: invoice.number,
        ticketNumber: invoice.ticketNumber,
        seller: invoice.seller,
        customerName: invoice.customerName,
        customerNiu: invoice.customerNiu,
        reason: motive,
        refundMethod: refundMethod.label,
        authorizedByName: authorizer.displayName,
        restocked: restock,
        lines: lines,
        tax: TaxBreakdown.fromInclTax(total, vatRateBp: invoice.tax.vatRateBp),
      );
      final previousHash = last?.contentHash ?? genesisHash;
      final content = canonicalJson(document.toJson());
      final row = await _db
          .into(_db.creditNotes)
          .insertReturning(
            CreditNotesCompanion.insert(
              id: _ids.newId(),
              series: series,
              sequence: sequence,
              number: number,
              invoiceId: invoiceId,
              orderId: orderId,
              issuedAt: now,
              authorizedBy: authorizer.id,
              reason: motive,
              refundMethod: refundMethod,
              restocked: restock,
              totalExclTaxXaf: document.tax.exclTaxXaf,
              vatXaf: document.tax.vatXaf,
              totalInclTaxXaf: total,
              content: content,
              previousHash: previousHash,
              contentHash: sealPiece(content, previousHash),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _outbox.record(
        table: _db.creditNotes.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      if (restock) await _restock(orderId, lines, number);
      final order = await (_db.select(
        _db.orders,
      )..where((o) => o.id.equals(orderId))).getSingle();
      final pointsReversed = order.customerId == null
          ? 0
          : await _loyalty.reverseForOrder(
              customerId: order.customerId!,
              orderId: order.id,
              refundedXaf: total,
              note: 'Avoir $number',
            );
      await _audit.record(
        AuditAction.refund,
        entityTable: _db.creditNotes.actualTableName,
        entityId: row.id,
        staffId: authorizer.id,
        amountXaf: total,
        reason: motive,
        details: {
          'number': number,
          'invoiceNumber': invoice.number,
          'ticketNumber': invoice.ticketNumber,
          'refundMethod': refundMethod.name,
          'restocked': restock,
          'pointsReversed': pointsReversed,
          'contentHash': row.contentHash,
        },
      );
      return row;
    });
  }

  /// Vérifie chaque série d'avoirs (numéros continus, chaînage, contenu).
  Future<List<String>> verifyCreditNotes() async {
    final rows = await _db.select(_db.creditNotes).get();
    return verifySealedSeries([
      for (final r in rows)
        SealedPiece(
          series: r.series,
          sequence: r.sequence,
          number: r.number,
          content: r.content,
          previousHash: r.previousHash,
          contentHash: r.contentHash,
        ),
    ]);
  }

  Future<InvoiceRow> _invoice(String invoiceId) async {
    final row = await (_db.select(
      _db.invoices,
    )..where((i) => i.id.equals(invoiceId))).getSingleOrNull();
    if (row == null) throw const InvoicingException('Facture introuvable.');
    return row;
  }

  /// Montant du ticket réglé autrement qu'en points de fidélité.
  Future<int> _paidInMoney(String orderId) {
    final p = _db.payments;
    final sum = p.amountXaf.sum();
    return (_db.selectOnly(p)
          ..addColumns([sum])
          ..where(
            p.orderId.equals(orderId) &
                p.deletedAt.isNull() &
                p.method.equals(PaymentMethod.loyalty.name).not(),
          ))
        .map((r) => r.read(sum) ?? 0)
        .getSingle();
  }

  /// Remet en stock les ingrédients des lignes remboursées. Les lignes de
  /// facture suivent l'ordre des lignes du ticket (voir
  /// [DriftInvoiceRepository.issue]).
  Future<void> _restock(
    String orderId,
    List<CreditNoteLine> lines,
    String number,
  ) async {
    final orderLines =
        await (_db.select(_db.orderLines)
              ..where((l) => l.orderId.equals(orderId) & l.deletedAt.isNull())
              ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
            .get();
    final returned = <String, double>{};
    for (final line in lines) {
      if (line.invoiceLineIndex >= orderLines.length) continue;
      final menuItemId = orderLines[line.invoiceLineIndex].menuItemId;
      final recipe =
          await (_db.select(_db.recipeLines)..where(
                (r) => r.menuItemId.equals(menuItemId) & r.deletedAt.isNull(),
              ))
              .get();
      for (final r in recipe) {
        returned.update(
          r.stockItemId,
          (q) => q + r.quantity * line.quantity,
          ifAbsent: () => r.quantity * line.quantity,
        );
      }
    }
    for (final MapEntry(key: itemId, value: quantity) in returned.entries) {
      if (quantity == 0) continue;
      await _stock.addMovement(
        stockItemId: itemId,
        delta: quantity,
        reason: StockMovementReason.returned,
        orderId: orderId,
        note: 'Avoir $number',
      );
    }
  }

  /// Série d'avoirs de l'appareil, dérivée du préfixe des tickets.
  Future<String> _series() async {
    final prefix =
        await (_db.select(_db.localSettings)
              ..where((s) => s.key.equals(DriftPosRepository.ticketPrefixKey)))
            .getSingleOrNull();
    return 'A${prefix?.value ?? DriftPosRepository.defaultTicketPrefix}';
  }
}
