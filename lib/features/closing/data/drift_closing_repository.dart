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
import 'package:gestia/features/closing/domain/z_report.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:meta/meta.dart';

/// Rapport Z émis et son contenu figé.
@immutable
class ClosedZReport {
  const ClosedZReport({required this.row, required this.document});

  final ZReportRow row;
  final ZReportDocument document;
}

/// Pièces pas encore clôturées, et le rapport qu'elles produiraient.
@immutable
class _Pending {
  const _Pending(
    this.document,
    this.orderIds,
    this.creditNoteIds,
    this.receptionPaymentIds,
  );

  final ZReportDocument document;
  final List<String> orderIds;
  final List<String> creditNoteIds;
  final List<String> receptionPaymentIds;
}

/// Clôture Z : arrêté séquentiel et inaltérable des ventes.
///
/// Chaque clôture couvre les tickets clos (payés ou annulés), les avoirs et
/// les paiements de la réception (acomptes, soldes de séjour) pas encore
/// couverts par un Z, quel que soit l'appareil d'origine : un
/// ticket synchronisé en retard tombe dans la clôture suivante, jamais
/// dans l'oubli. Une fois clôturés, les tickets, leurs lignes et leurs
/// paiements sont figés par des déclencheurs SQLite.
///
/// À faire sur la caisse principale : les liens Z -> pièces restent sur
/// l'appareil qui clôture.
class DriftClosingRepository {
  DriftClosingRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  static const _numberDigits = 6;
  static const ordersTable = 'orders';
  static const creditNotesTable = 'credit_notes';
  static const receptionPaymentsTable = 'reservation_payments';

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

  late final _staff = StaffDirectory(
    db: _db,
    ids: _ids,
    clock: _clock,
    deviceId: _deviceId,
  );

  static ZReportDocument documentOf(ZReportRow row) => ZReportDocument.fromJson(
    (jsonDecode(row.content) as Map).cast<String, Object?>(),
  );

  Stream<List<ClosedZReport>> watchReports({int limit = 100}) =>
      (_db.select(_db.zReports)
            ..orderBy([(z) => OrderingTerm.desc(z.closedAt)])
            ..limit(limit))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                ClosedZReport(row: r, document: documentOf(r)),
            ],
          );

  /// Rapport X : ce que la prochaine clôture arrêterait, sans rien écrire.
  Future<ZReportDocument> preview({
    int openingFloatXaf = 0,
    int countedCashXaf = 0,
    String closedByName = '',
  }) async {
    final pending = await _pending(
      closedByName: closedByName,
      openingFloatXaf: openingFloatXaf,
      countedCashXaf: countedCashXaf,
    );
    return pending.document;
  }

  /// Clôture la période : rapport Z numéroté, scellé, journalisé. Les
  /// pièces couvertes deviennent inaltérables.
  Future<ZReportRow> close({
    required String closedBy,
    required int openingFloatXaf,
    required int countedCashXaf,
  }) {
    if (openingFloatXaf < 0 || countedCashXaf < 0) {
      throw const AuthorizationException(
        'Fond de caisse et espèces comptées ne peuvent être négatifs.',
      );
    }
    return _db.transaction(() async {
      final staff = await _staff.require(
        closedBy,
        StaffPermissions.zReport,
        action: 'Clôture Z',
      );
      final pending = await _pending(
        closedByName: staff.displayName,
        openingFloatXaf: openingFloatXaf,
        countedCashXaf: countedCashXaf,
      );
      final d = pending.document;
      final series = await _series();
      final last = await _last(series);
      final sequence = (last?.sequence ?? 0) + 1;
      final content = canonicalJson(d.toJson());
      final previousHash = last?.contentHash ?? genesisHash;
      final row = await _db
          .into(_db.zReports)
          .insertReturning(
            ZReportsCompanion.insert(
              id: _ids.newId(),
              series: series,
              sequence: sequence,
              number: d.number,
              periodStart: Value(d.periodStart),
              closedAt: d.closedAt,
              closedBy: staff.id,
              netSalesXaf: d.netSalesXaf,
              expectedCashXaf: d.expectedCashXaf,
              countedCashXaf: d.countedCashXaf,
              grandTotalXaf: d.grandTotalXaf,
              content: content,
              previousHash: previousHash,
              contentHash: sealPiece(content, previousHash),
              createdAt: d.closedAt,
              updatedAt: d.closedAt,
              originDeviceId: _deviceId,
            ),
          );
      await _db.batch((b) {
        b.insertAll(_db.zReportItems, [
          for (final id in pending.orderIds)
            ZReportItemsCompanion.insert(
              zReportId: row.id,
              entityTable: ordersTable,
              entityId: id,
            ),
          for (final id in pending.creditNoteIds)
            ZReportItemsCompanion.insert(
              zReportId: row.id,
              entityTable: creditNotesTable,
              entityId: id,
            ),
          for (final id in pending.receptionPaymentIds)
            ZReportItemsCompanion.insert(
              zReportId: row.id,
              entityTable: receptionPaymentsTable,
              entityId: id,
            ),
        ]);
      });
      await _outbox.record(
        table: _db.zReports.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      await _audit.record(
        AuditAction.zReportClosed,
        entityTable: _db.zReports.actualTableName,
        entityId: row.id,
        staffId: staff.id,
        amountXaf: d.netSalesXaf,
        details: {
          'number': d.number,
          'tickets': d.ticketCount,
          'creditNotes': d.creditNoteCount,
          'receptionPayments': d.receptionCount,
          'expectedCashXaf': d.expectedCashXaf,
          'countedCashXaf': d.countedCashXaf,
          'cashVarianceXaf': d.cashVarianceXaf,
          'grandTotalXaf': d.grandTotalXaf,
          'contentHash': row.contentHash,
        },
      );
      return row;
    });
  }

  /// Vérifie chaque série de Z (numéros continus, chaînage, contenu).
  Future<List<String>> verifyReports() async {
    final rows = await _db.select(_db.zReports).get();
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

  Future<_Pending> _pending({
    required String closedByName,
    required int openingFloatXaf,
    required int countedCashXaf,
  }) async {
    final items = _db.zReportItems;
    Expression<bool> notClosed(GeneratedColumn<String> id, String table) =>
        id.isNotInQuery(
          _db.selectOnly(items)
            ..addColumns([items.entityId])
            ..where(items.entityTable.equals(table)),
        );

    final orders =
        await (_db.select(_db.orders)
              ..where(
                (o) =>
                    o.deletedAt.isNull() &
                    o.status.isIn([
                      OrderStatus.paid.name,
                      OrderStatus.cancelled.name,
                    ]) &
                    notClosed(o.id, ordersTable),
              )
              ..orderBy([(o) => OrderingTerm.asc(o.closedAt)]))
            .get();
    final paid = [
      for (final o in orders)
        if (o.status == OrderStatus.paid) o,
    ];
    final cancelled = [
      for (final o in orders)
        if (o.status == OrderStatus.cancelled) o,
    ];
    final paidIds = [for (final o in paid) o.id];
    final payments = paidIds.isEmpty
        ? <PaymentRow>[]
        : await (_db.select(_db.payments)
                ..where((p) => p.orderId.isIn(paidIds) & p.deletedAt.isNull()))
              .get();
    final cancelledIds = [for (final o in cancelled) o.id];
    final cancelAudit = cancelledIds.isEmpty
        ? <AuditEntryRow>[]
        : await (_db.select(_db.auditEntries)..where(
                (a) =>
                    a.action.equals(AuditAction.orderCancelled.name) &
                    a.entityId.isIn(cancelledIds),
              ))
              .get();
    final cancelAmounts = {
      for (final a in cancelAudit) a.entityId!: a.amountXaf ?? 0,
    };
    final notes =
        await (_db.select(_db.creditNotes)
              ..where(
                (c) => c.deletedAt.isNull() & notClosed(c.id, creditNotesTable),
              )
              ..orderBy([(c) => OrderingTerm.asc(c.issuedAt)]))
            .get();
    final receptionPayments =
        await (_db.select(_db.reservationPayments)
              ..where(
                (p) =>
                    p.deletedAt.isNull() &
                    notClosed(p.id, receptionPaymentsTable),
              )
              ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
            .get();

    final profile = await (_db.select(
      _db.businessProfiles,
    )..where((p) => p.id.equals('main'))).getSingleOrNull();
    final series = await _series();
    final last = await _last(series);
    final number =
        '$series-${((last?.sequence ?? 0) + 1).toString().padLeft(_numberDigits, '0')}';
    final document = ZReportBuilder.build(
      number: number,
      periodStart: last?.closedAt,
      closedAt: _clock.now(),
      establishment: profile == null
          ? 'Restaurant'
          : profile.tradeName ?? profile.legalName,
      niu: profile?.niu,
      closedByName: closedByName,
      sales: [
        for (final o in paid)
          ZSale(
            totalXaf: o.totalXaf,
            payments: [
              for (final p in payments)
                if (p.orderId == o.id)
                  (
                    p.method.label,
                    p.amountXaf,
                    p.method == PaymentMethod.loyalty,
                  ),
            ],
          ),
      ],
      refunds: [
        for (final n in notes)
          ZRefund(
            method: n.refundMethod.label,
            amountXaf: n.totalInclTaxXaf,
            isCash: n.refundMethod == PaymentMethod.cash,
          ),
      ],
      cancelledAmountsXaf: [
        for (final o in cancelled) cancelAmounts[o.id] ?? o.totalXaf,
      ],
      vatRateBp: (profile?.taxRegime.collectsVat ?? true)
          ? cameroonVatRateBp
          : 0,
      openingFloatXaf: openingFloatXaf,
      countedCashXaf: countedCashXaf,
      previousGrandTotalXaf: last?.grandTotalXaf ?? 0,
      cashLabel: PaymentMethod.cash.label,
      reception: [
        for (final p in receptionPayments)
          ZReceptionPayment(
            method: p.method.label,
            amountXaf: p.amountXaf,
            isCash: p.method == PaymentMethod.cash,
          ),
      ],
    );
    return _Pending(
      document,
      [for (final o in orders) o.id],
      [for (final n in notes) n.id],
      [for (final p in receptionPayments) p.id],
    );
  }

  Future<ZReportRow?> _last(String series) =>
      (_db.select(_db.zReports)
            ..where((z) => z.series.equals(series))
            ..orderBy([(z) => OrderingTerm.desc(z.sequence)])
            ..limit(1))
          .getSingleOrNull();

  /// Série de Z de l'appareil, dérivée du préfixe des tickets.
  Future<String> _series() async {
    final prefix =
        await (_db.select(_db.localSettings)
              ..where((s) => s.key.equals(DriftPosRepository.ticketPrefixKey)))
            .getSingleOrNull();
    return 'Z${prefix?.value ?? DriftPosRepository.defaultTicketPrefix}';
  }
}
