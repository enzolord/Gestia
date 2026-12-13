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
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';
import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:meta/meta.dart';

/// Règle de facturation non respectée. Le message s'affiche tel quel.
@immutable
class InvoicingException implements Exception {
  const InvoicingException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Saisie de l'identité légale de l'établissement.
@immutable
class BusinessProfileInput {
  const BusinessProfileInput({
    required this.legalName,
    required this.niu,
    required this.address,
    required this.city,
    required this.taxRegime,
    this.tradeName,
    this.rccm,
    this.phone,
    this.taxCenter,
  });

  final String legalName;
  final String? tradeName;
  final String niu;
  final String? rccm;
  final String address;
  final String city;
  final String? phone;
  final TaxRegime taxRegime;
  final String? taxCenter;
}

/// Ticket payé pas encore facturé.
@immutable
class InvoiceableOrder {
  const InvoiceableOrder({
    required this.orderId,
    required this.ticketNumber,
    required this.totalXaf,
    required this.closedAt,
    this.customerName,
  });

  final String orderId;
  final String ticketNumber;
  final int totalXaf;
  final DateTime closedAt;
  final String? customerName;
}

/// Facture émise et son état de transmission à la DGI (`null` si elle a
/// été émise sur un autre appareil).
@immutable
class IssuedInvoice {
  const IssuedInvoice({required this.row, required this.document, this.status});

  final InvoiceRow row;
  final InvoiceDocument document;
  final EInvoiceStatus? status;
}

/// Facturation conforme : numérotation continue, contenu figé et scellé,
/// file de transmission DGI hors ligne.
class DriftInvoiceRepository {
  DriftInvoiceRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  static const profileId = 'main';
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

  // --- Identité de l'établissement ----------------------------------------

  Stream<BusinessProfileRow?> watchProfile() => (_db.select(
    _db.businessProfiles,
  )..where((p) => p.id.equals(profileId))).watchSingleOrNull();

  Future<BusinessProfileRow?> profile() => (_db.select(
    _db.businessProfiles,
  )..where((p) => p.id.equals(profileId))).getSingleOrNull();

  Future<void> saveProfile(BusinessProfileInput input) {
    String? blankToNull(String? v) =>
        v == null || v.trim().isEmpty ? null : v.trim();
    final niu = input.niu.trim().toUpperCase();
    if (input.legalName.trim().isEmpty ||
        niu.isEmpty ||
        input.address.trim().isEmpty ||
        input.city.trim().isEmpty) {
      throw const InvoicingException(
        'Raison sociale, NIU, adresse et ville sont obligatoires.',
      );
    }
    return _db.transaction(() async {
      final now = _clock.now();
      final existing = await profile();
      final row = BusinessProfileRow(
        id: profileId,
        legalName: input.legalName.trim(),
        tradeName: blankToNull(input.tradeName),
        niu: niu,
        rccm: blankToNull(input.rccm),
        address: input.address.trim(),
        city: input.city.trim(),
        phone: blankToNull(input.phone),
        taxRegime: input.taxRegime,
        taxCenter: blankToNull(input.taxCenter),
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        originDeviceId: existing?.originDeviceId ?? _deviceId,
      );
      await _db.into(_db.businessProfiles).insertOnConflictUpdate(row);
      await _outbox.record(
        table: _db.businessProfiles.actualTableName,
        entityId: row.id,
        operation: SyncOperation.upsert,
        payload: row.toJson(),
      );
      await _audit.record(
        AuditAction.businessProfileChanged,
        entityTable: _db.businessProfiles.actualTableName,
        entityId: row.id,
        details: {
          'niu': row.niu,
          'taxRegime': row.taxRegime.name,
          if (existing != null && existing.niu != row.niu)
            'previousNiu': existing.niu,
          if (existing != null && existing.taxRegime != row.taxRegime)
            'previousTaxRegime': existing.taxRegime.name,
        },
      );
    });
  }

  // --- Factures ------------------------------------------------------------

  /// Tickets payés sans facture, du plus récent au plus ancien.
  Stream<List<InvoiceableOrder>> watchInvoiceableOrders({int limit = 50}) {
    final o = _db.orders;
    final c = _db.customers;
    final query =
        _db.select(o).join([leftOuterJoin(c, c.id.equalsExp(o.customerId))])
          ..where(
            o.deletedAt.isNull() &
                o.status.equals(OrderStatus.paid.name) &
                o.id.isNotInQuery(
                  _db.selectOnly(_db.invoices)
                    ..addColumns([_db.invoices.orderId])
                    ..where(_db.invoices.orderId.isNotNull()),
                ) &
                // Ticket mis sur la chambre : facturé avec le séjour.
                o.id.isNotInQuery(
                  _db.selectOnly(_db.roomCharges)
                    ..addColumns([_db.roomCharges.orderId])
                    ..where(_db.roomCharges.deletedAt.isNull()),
                ),
          )
          ..orderBy([OrderingTerm.desc(o.closedAt)])
          ..limit(limit);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          InvoiceableOrder(
            orderId: r.readTable(o).id,
            ticketNumber: r.readTable(o).ticketNumber,
            totalXaf: r.readTable(o).totalXaf,
            closedAt: r.readTable(o).closedAt ?? r.readTable(o).updatedAt,
            customerName: r.readTableOrNull(c)?.fullName,
          ),
      ],
    );
  }

  Stream<List<IssuedInvoice>> watchInvoices({int limit = 100}) {
    final i = _db.invoices;
    final s = _db.eInvoiceSubmissions;
    final query =
        _db.select(i).join([leftOuterJoin(s, s.invoiceId.equalsExp(i.id))])
          ..orderBy([OrderingTerm.desc(i.issuedAt)])
          ..limit(limit);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          IssuedInvoice(
            row: r.readTable(i),
            document: documentOf(r.readTable(i)),
            status: r.readTableOrNull(s)?.status,
          ),
      ],
    );
  }

  static InvoiceDocument documentOf(InvoiceRow row) => InvoiceDocument.fromJson(
    (jsonDecode(row.content) as Map).cast<String, Object?>(),
  );

  /// Émet la facture d'un ticket payé. Une seule facture par ticket.
  Future<InvoiceRow> issue(
    String orderId, {
    String? customerName,
    String? customerNiu,
  }) {
    return _db.transaction(() async {
      final seller = await _requireProfile();
      final order =
          await (_db.select(_db.orders)
                ..where((o) => o.id.equals(orderId) & o.deletedAt.isNull()))
              .getSingleOrNull();
      if (order == null) throw const InvoicingException('Ticket introuvable.');
      if (order.status != OrderStatus.paid) {
        throw const InvoicingException('Seul un ticket payé se facture.');
      }
      final already = await (_db.select(
        _db.invoices,
      )..where((i) => i.orderId.equals(orderId))).getSingleOrNull();
      if (already != null) {
        throw InvoicingException(
          'Ce ticket est déjà facturé (${already.number}).',
        );
      }
      final charge =
          await (_db.select(
                _db.roomCharges,
              )..where((c) => c.orderId.equals(orderId) & c.deletedAt.isNull()))
              .getSingleOrNull();
      if (charge != null) {
        throw const InvoicingException(
          'Ticket mis sur la chambre : il sera facturé avec le séjour.',
        );
      }
      final lines =
          await (_db.select(_db.orderLines)
                ..where((l) => l.orderId.equals(orderId) & l.deletedAt.isNull())
                ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
              .get();
      final payments =
          await (_db.select(_db.payments)
                ..where((p) => p.orderId.equals(orderId) & p.deletedAt.isNull())
                ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
              .get();
      final customer = order.customerId == null
          ? null
          : await (_db.select(
              _db.customers,
            )..where((c) => c.id.equals(order.customerId!))).getSingleOrNull();
      final staff = await (_db.select(
        _db.staffMembers,
      )..where((s) => s.id.equals(order.staffId))).getSingleOrNull();

      return await _seal(
        document: (number, issuedAt) => InvoiceDocument(
          number: number,
          issuedAt: issuedAt,
          ticketNumber: order.ticketNumber,
          seller: _sellerOf(seller),
          customerName: _blankToNull(customerName) ?? customer?.fullName,
          customerNiu: _blankToNull(customerNiu)?.toUpperCase(),
          staffName: staff?.displayName,
          lines: [
            for (final l in lines)
              InvoiceLine(
                name: l.nameSnapshot,
                quantity: l.quantity,
                unitPriceXaf: l.unitPriceXaf,
              ),
          ],
          payments: [
            for (final p in payments)
              InvoicePayment(method: p.method.label, amountXaf: p.amountXaf),
          ],
          tax: _tax(
            seller,
            lines.fold(0, (s, l) => s + l.quantity * l.unitPriceXaf),
          ),
        ),
        orderId: orderId,
        staffId: order.staffId,
        auditDetails: {'ticketNumber': order.ticketNumber},
      );
    });
  }

  /// Facture du séjour [reservationId], une fois le client parti :
  /// hébergement (nuits × tarif figé) et détail des tickets mis sur la
  /// chambre, réglés par les paiements de la réception. Une seule facture
  /// par séjour ; les tickets qu'elle reprend ne se facturent plus à part.
  Future<InvoiceRow> issueForStay(
    String reservationId, {
    String? customerName,
    String? customerNiu,
  }) {
    return _db.transaction(() async {
      final seller = await _requireProfile();
      final stay =
          await (_db.select(_db.reservations)..where(
                (r) => r.id.equals(reservationId) & r.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (stay == null) throw const InvoicingException('Séjour introuvable.');
      if (stay.status != ReservationStatus.checkedOut) {
        throw const InvoicingException(
          'La facture du séjour s’émet après le départ du client.',
        );
      }
      final already = await (_db.select(
        _db.invoices,
      )..where((i) => i.reservationId.equals(reservationId))).getSingleOrNull();
      if (already != null) {
        throw InvoicingException(
          'Ce séjour est déjà facturé (${already.number}).',
        );
      }
      final room = await (_db.select(
        _db.rooms,
      )..where((r) => r.id.equals(stay.roomId))).getSingle();
      final roomType = await (_db.select(
        _db.roomTypes,
      )..where((t) => t.id.equals(room.roomTypeId))).getSingleOrNull();
      final card = await (_db.select(
        _db.guestRegistrations,
      )..where((g) => g.reservationId.equals(reservationId))).getSingleOrNull();
      final nights = stay.departureDate.difference(stay.arrivalDate).inDays;

      final c = _db.roomCharges;
      final charged =
          await (_db.select(c).join([
                  innerJoin(_db.orders, _db.orders.id.equalsExp(c.orderId)),
                ])
                ..where(
                  c.reservationId.equals(reservationId) & c.deletedAt.isNull(),
                )
                ..orderBy([OrderingTerm.asc(c.createdAt)]))
              .get();
      final orderIds = [for (final r in charged) r.readTable(c).orderId];
      // Tickets facturés à part avant la v13 : jamais deux fois.
      final invoicedApart = orderIds.isEmpty
          ? <String>{}
          : {
              for (final i in await (_db.select(
                _db.invoices,
              )..where((i) => i.orderId.isIn(orderIds))).get())
                i.orderId!,
            };
      final ticketLines = orderIds.isEmpty
          ? <OrderLineRow>[]
          : await (_db.select(_db.orderLines)
                  ..where(
                    (l) =>
                        l.orderId.isIn(orderIds) &
                        l.orderId.isNotIn(invoicedApart) &
                        l.deletedAt.isNull(),
                  )
                  ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]))
                .get();
      final ticketNumbers = {
        for (final r in charged)
          r.readTable(c).orderId: r.readTable(_db.orders).ticketNumber,
      };
      final lines = [
        InvoiceLine(
          name:
              'Hébergement chambre ${room.number}'
              '${roomType == null ? '' : ' (${roomType.name})'} · nuit',
          quantity: nights,
          unitPriceXaf: stay.nightlyRateXaf,
        ),
        for (final orderId in orderIds)
          if (!invoicedApart.contains(orderId))
            for (final l in ticketLines)
              if (l.orderId == orderId)
                InvoiceLine(
                  name: '${l.nameSnapshot} (ticket ${ticketNumbers[orderId]})',
                  quantity: l.quantity,
                  unitPriceXaf: l.unitPriceXaf,
                ),
      ];
      final total = lines.fold(0, (s, l) => s + l.totalXaf);
      final paid = <String, int>{};
      for (final p
          in await (_db.select(_db.reservationPayments)
                ..where(
                  (p) =>
                      p.reservationId.equals(reservationId) &
                      p.deletedAt.isNull(),
                )
                ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
              .get()) {
        paid.update(
          p.method.label,
          (v) => v + p.amountXaf,
          ifAbsent: () => p.amountXaf,
        );
      }
      final paidTotal = paid.values.fold(0, (s, v) => s + v);
      // Part des paiements qui a réglé des tickets déjà facturés à part.
      final settledApart = [
        for (final r in charged)
          if (invoicedApart.contains(r.readTable(c).orderId))
            r.readTable(c).amountXaf,
      ].fold(0, (s, v) => s + v);
      final change = paidTotal - settledApart - total;
      final stayLabel =
          '${stay.reference} · chambre ${room.number} · '
          'du ${_day(stay.arrivalDate)} au ${_day(stay.departureDate)}';
      return await _seal(
        document: (number, issuedAt) => InvoiceDocument(
          number: number,
          issuedAt: issuedAt,
          ticketNumber: stay.reference,
          stay: stayLabel,
          seller: _sellerOf(seller),
          customerName:
              _blankToNull(customerName) ?? card?.fullName ?? stay.guestName,
          customerNiu: _blankToNull(customerNiu)?.toUpperCase(),
          lines: lines,
          payments: [
            for (final e in paid.entries)
              InvoicePayment(method: e.key, amountXaf: e.value),
            if (settledApart > 0)
              InvoicePayment(
                method: 'Tickets facturés à part',
                amountXaf: -settledApart,
              ),
            if (change > 0)
              InvoicePayment(method: 'Rendu au client', amountXaf: -change),
          ],
          tax: _tax(seller, total),
        ),
        reservationId: reservationId,
        auditDetails: {'reservation': stay.reference},
      );
    });
  }

  /// Facture du séjour, s'il a été facturé.
  Stream<IssuedInvoice?> watchStayInvoice(String reservationId) {
    final i = _db.invoices;
    final s = _db.eInvoiceSubmissions;
    final query = _db.select(i).join([
      leftOuterJoin(s, s.invoiceId.equalsExp(i.id)),
    ])..where(i.reservationId.equals(reservationId));
    return query.watchSingleOrNull().map(
      (r) => r == null
          ? null
          : IssuedInvoice(
              row: r.readTable(i),
              document: documentOf(r.readTable(i)),
              status: r.readTableOrNull(s)?.status,
            ),
    );
  }

  Future<BusinessProfileRow> _requireProfile() async {
    final seller = await profile();
    if (seller == null) {
      throw const InvoicingException(
        'Renseignez d’abord l’identité de l’établissement (NIU, adresse).',
      );
    }
    return seller;
  }

  static InvoiceSeller _sellerOf(BusinessProfileRow seller) => InvoiceSeller(
    legalName: seller.legalName,
    tradeName: seller.tradeName,
    niu: seller.niu,
    rccm: seller.rccm,
    address: seller.address,
    city: seller.city,
    phone: seller.phone,
    taxRegime: seller.taxRegime,
    taxCenter: seller.taxCenter,
  );

  static TaxBreakdown _tax(BusinessProfileRow seller, int inclTaxXaf) =>
      TaxBreakdown.fromInclTax(
        inclTaxXaf,
        vatRateBp: seller.taxRegime.collectsVat ? cameroonVatRateBp : 0,
      );

  static String _day(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/'
      '${d.month.toString().padLeft(2, '0')}/${d.year}';

  /// Numérote, fige, scelle et chaîne la facture ; la met en file DGI et la
  /// journalise. À appeler dans une transaction.
  Future<InvoiceRow> _seal({
    required InvoiceDocument Function(String number, DateTime issuedAt)
    document,
    String? orderId,
    String? reservationId,
    String? staffId,
    Map<String, Object?> auditDetails = const {},
  }) async {
    final series = await _series();
    final last =
        await (_db.select(_db.invoices)
              ..where((i) => i.series.equals(series))
              ..orderBy([(i) => OrderingTerm.desc(i.sequence)])
              ..limit(1))
            .getSingleOrNull();
    final sequence = (last?.sequence ?? 0) + 1;
    final number = '$series-${sequence.toString().padLeft(_numberDigits, '0')}';
    final now = _clock.now();
    final doc = document(number, now);
    final previousHash = last?.contentHash ?? genesisHash;
    final content = canonicalJson(doc.toJson());
    final row = await _db
        .into(_db.invoices)
        .insertReturning(
          InvoicesCompanion.insert(
            id: _ids.newId(),
            series: series,
            sequence: sequence,
            number: number,
            orderId: Value(orderId),
            reservationId: Value(reservationId),
            issuedAt: now,
            staffId: Value(staffId),
            totalExclTaxXaf: doc.tax.exclTaxXaf,
            vatXaf: doc.tax.vatXaf,
            totalInclTaxXaf: doc.tax.inclTaxXaf,
            content: content,
            previousHash: previousHash,
            contentHash: sealInvoice(content, previousHash),
            createdAt: now,
            updatedAt: now,
            originDeviceId: _deviceId,
          ),
        );
    await _outbox.record(
      table: _db.invoices.actualTableName,
      entityId: row.id,
      operation: SyncOperation.upsert,
      payload: row.toJson(),
    );
    await _db
        .into(_db.eInvoiceSubmissions)
        .insert(
          EInvoiceSubmissionsCompanion.insert(
            invoiceId: row.id,
            status: EInvoiceStatus.queued,
            updatedAt: now,
          ),
        );
    await _audit.record(
      AuditAction.invoiceIssued,
      entityTable: _db.invoices.actualTableName,
      entityId: row.id,
      staffId: staffId,
      amountXaf: doc.tax.inclTaxXaf,
      details: {
        'number': number,
        ...auditDetails,
        'contentHash': row.contentHash,
      },
    );
    return row;
  }

  /// Empreinte d'une facture : contenu canonique + empreinte précédente.
  static String sealInvoice(String content, String previousHash) =>
      sha256Hex('$previousHash\n$content');

  /// Vérifie chaque série : numéros continus, chaînage et contenu intacts.
  /// Renvoie les numéros en défaut (vide si tout est conforme).
  Future<List<String>> verifyInvoices() async {
    final rows =
        await (_db.select(_db.invoices)..orderBy([
              (i) => OrderingTerm.asc(i.series),
              (i) => OrderingTerm.asc(i.sequence),
            ]))
            .get();
    final problems = <String>[];
    String? series;
    var expected = 1;
    var previous = genesisHash;
    for (final row in rows) {
      if (row.series != series) {
        series = row.series;
        expected = 1;
        previous = genesisHash;
      }
      if (row.sequence != expected) {
        problems.add('${row.number} : numéro manquant avant celui-ci');
      } else if (row.previousHash != previous ||
          sealInvoice(row.content, row.previousHash) != row.contentHash) {
        problems.add('${row.number} : contenu ou chaînage altéré');
      }
      expected = row.sequence + 1;
      previous = row.contentHash;
    }
    return problems;
  }

  /// Transmet à la DGI les factures en attente émises sur cet appareil.
  /// Renvoie le nombre de factures acceptées.
  Future<int> submitPending(EInvoicingGateway gateway) async {
    final s = _db.eInvoiceSubmissions;
    final pending =
        await (_db.select(s).join([
                innerJoin(_db.invoices, _db.invoices.id.equalsExp(s.invoiceId)),
              ])
              ..where(s.status.equals(EInvoiceStatus.queued.name))
              ..orderBy([OrderingTerm.asc(_db.invoices.issuedAt)]))
            .get();
    var accepted = 0;
    for (final r in pending) {
      final submission = r.readTable(s);
      final invoice = r.readTable(_db.invoices);
      final result = await gateway.submit(
        invoiceNumber: invoice.number,
        contentHash: invoice.contentHash,
        payload: documentOf(invoice).toJson(),
      );
      final update = switch (result) {
        EInvoiceAccepted(:final reference) => EInvoiceSubmissionsCompanion(
          status: const Value(EInvoiceStatus.accepted),
          platformReference: Value(reference),
          lastError: const Value(null),
        ),
        EInvoiceRejected(:final reason) => EInvoiceSubmissionsCompanion(
          status: const Value(EInvoiceStatus.rejected),
          lastError: Value(reason),
        ),
        EInvoiceRetryLater(:final reason) => EInvoiceSubmissionsCompanion(
          lastError: Value(reason),
        ),
      };
      await (_db.update(s)..where((x) => x.invoiceId.equals(invoice.id))).write(
        update.copyWith(
          attempts: Value(submission.attempts + 1),
          updatedAt: Value(_clock.now()),
        ),
      );
      if (result is EInvoiceAccepted) accepted++;
      // Plateforme indisponible : inutile d'insister pour les suivantes.
      if (result is EInvoiceRetryLater) break;
    }
    return accepted;
  }

  /// Série de factures de l'appareil, dérivée du préfixe des tickets.
  Future<String> _series() async {
    final prefix =
        await (_db.select(_db.localSettings)
              ..where((s) => s.key.equals(DriftPosRepository.ticketPrefixKey)))
            .getSingleOrNull();
    return 'F${prefix?.value ?? DriftPosRepository.defaultTicketPrefix}';
  }

  static String? _blankToNull(String? v) =>
      v == null || v.trim().isEmpty ? null : v.trim();
}
