import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

class DriftCustomerRepository implements CustomerRepository {
  DriftCustomerRepository({
    required this._db,
    required this._ids,
    required this._clock,
    required this._deviceId,
  });

  final AppDatabase _db;
  final IdGenerator _ids;
  final Clock _clock;
  final String _deviceId;

  OutboxRecorder get _outbox => OutboxRecorder(_db, _clock);

  // --- Écriture ------------------------------------------------------------

  @override
  Future<Customer> create({
    required String fullName,
    required String phone,
    String? notes,
    bool marketingConsent = false,
  }) async {
    final name = _validName(fullName);
    final e164 = _validPhone(phone);
    return await _db.transaction(() async {
      await _ensurePhoneFree(e164);
      final now = _clock.now();
      final inserted = await _db
          .into(_db.customers)
          .insertReturning(
            CustomersCompanion.insert(
              id: _ids.newId(),
              fullName: name,
              phone: Value(e164),
              notes: Value(_blankToNull(notes)),
              marketingConsent: Value(marketingConsent),
              consentUpdatedAt: Value(marketingConsent ? now : null),
              createdAt: now,
              updatedAt: now,
              originDeviceId: _deviceId,
            ),
          );
      await _record(inserted);
      return (await _load(inserted.id))!;
    });
  }

  @override
  Future<Customer> update(
    String id, {
    required String fullName,
    required String phone,
    String? notes,
  }) async {
    final name = _validName(fullName);
    final e164 = _validPhone(phone);
    return await _db.transaction(() async {
      final row = await _row(id);
      await _ensurePhoneFree(e164, exceptId: id);
      final updated = row.copyWith(
        fullName: name,
        phone: Value(e164),
        notes: Value(_blankToNull(notes)),
        updatedAt: _clock.now(),
      );
      await _db.update(_db.customers).replace(updated);
      await _record(updated);
      return (await _load(id))!;
    });
  }

  @override
  Future<void> setMarketingConsent(String id, {required bool consent}) {
    return _db.transaction(() async {
      final row = await _row(id);
      if (row.marketingConsent == consent) return;
      final now = _clock.now();
      final updated = row.copyWith(
        marketingConsent: consent,
        consentUpdatedAt: Value(now),
        updatedAt: now,
      );
      await _db.update(_db.customers).replace(updated);
      await _record(updated);
    });
  }

  // --- Lecture -------------------------------------------------------------

  @override
  Future<Customer?> findByPhone(String phone) async {
    final e164 = PhoneNumber.normalize(phone);
    if (e164 == null) return null;
    final row =
        await (_db.select(_db.customers)
              ..where((t) => t.phone.equals(e164) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : await _load(row.id);
  }

  @override
  Future<Customer?> findById(String id) => _load(id);

  @override
  Stream<List<Customer>> watchAll({String query = ''}) {
    final q = query.trim().toLowerCase();
    final digits = q.replaceAll(RegExp(r'\D'), '');
    final filters = <String>[];
    final args = <Variable<Object>>[];
    if (q.isNotEmpty) {
      final conditions = ['lower(c.full_name) LIKE ?'];
      args.add(Variable.withString('%$q%'));
      if (digits.length >= 3) {
        conditions.add('c.phone LIKE ?');
        args.add(Variable.withString('%$digits%'));
      }
      filters.add('(${conditions.join(' OR ')})');
    }
    return _summaries(
      where: filters.join(' AND '),
      args: args,
    ).watch().map((rows) => rows.map(_fromSummary).toList());
  }

  @override
  Stream<Customer?> watchCustomer(String id) => _summaries(
    where: 'c.id = ?',
    args: [Variable.withString(id)],
  ).watch().map((rows) => rows.isEmpty ? null : _fromSummary(rows.first));

  @override
  Stream<List<CustomerTicket>> watchTickets(String customerId) {
    final query = _db.select(_db.orders)
      ..where((o) => o.customerId.equals(customerId) & o.deletedAt.isNull())
      ..orderBy([(o) => OrderingTerm.desc(o.createdAt)]);
    return query.watch().map(
      (rows) => [
        for (final o in rows)
          CustomerTicket(
            orderId: o.id,
            ticketNumber: o.ticketNumber,
            status: o.status,
            totalXaf: o.totalXaf,
            createdAt: o.createdAt,
            closedAt: o.closedAt,
          ),
      ],
    );
  }

  @override
  Stream<List<LoyaltyEntry>> watchLoyalty(String customerId) {
    final l = _db.loyaltyTransactions;
    final query =
        _db.select(l).join([
            leftOuterJoin(_db.orders, _db.orders.id.equalsExp(l.orderId)),
          ])
          ..where(l.customerId.equals(customerId) & l.deletedAt.isNull())
          ..orderBy([OrderingTerm.desc(l.createdAt)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          _entry(r.readTable(l), r.readTableOrNull(_db.orders)),
      ],
    );
  }

  // --- Interne -------------------------------------------------------------

  /// Clients avec solde de points et statistiques de visite.
  Selectable<QueryRow> _summaries({
    required String where,
    required List<Variable<Object>> args,
  }) {
    final paid = OrderStatus.paid.name;
    return _db.customSelect(
      'SELECT c.*, '
      '(SELECT COALESCE(SUM(l.points), 0) FROM loyalty_transactions l '
      ' WHERE l.customer_id = c.id AND l.deleted_at IS NULL) AS balance, '
      '(SELECT COUNT(*) FROM orders o WHERE o.customer_id = c.id '
      " AND o.deleted_at IS NULL AND o.status = '$paid') AS visits, "
      '(SELECT COALESCE(SUM(o.total_xaf), 0) FROM orders o '
      ' WHERE o.customer_id = c.id AND o.deleted_at IS NULL '
      " AND o.status = '$paid') AS spent, "
      '(SELECT MAX(o.closed_at) FROM orders o WHERE o.customer_id = c.id '
      " AND o.deleted_at IS NULL AND o.status = '$paid') AS last_visit "
      'FROM customers c WHERE c.deleted_at IS NULL '
      '${where.isEmpty ? '' : 'AND $where '}'
      'ORDER BY c.full_name COLLATE NOCASE',
      variables: args,
      readsFrom: {_db.customers, _db.loyaltyTransactions, _db.orders},
    );
  }

  Customer _fromSummary(QueryRow r) {
    final row = _db.customers.map(r.data);
    return Customer(
      id: row.id,
      fullName: row.fullName,
      phone: row.phone,
      notes: row.notes,
      loyaltyPoints: r.read<int>('balance'),
      marketingConsent: row.marketingConsent,
      consentUpdatedAt: row.consentUpdatedAt,
      visitCount: r.read<int>('visits'),
      totalSpentXaf: r.read<int>('spent'),
      lastVisitAt: r.readNullable<DateTime>('last_visit'),
    );
  }

  Future<Customer?> _load(String id) async {
    final rows = await _summaries(
      where: 'c.id = ?',
      args: [Variable.withString(id)],
    ).get();
    return rows.isEmpty ? null : _fromSummary(rows.first);
  }

  Future<CustomerRow> _row(String id) async {
    final row = await (_db.select(
      _db.customers,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (row == null) throw const CustomerException('Client introuvable.');
    return row;
  }

  Future<void> _ensurePhoneFree(String e164, {String? exceptId}) async {
    final query = _db.select(_db.customers)
      ..where((t) => t.phone.equals(e164) & t.deletedAt.isNull());
    final rows = await query.get();
    if (rows.any((r) => r.id != exceptId)) {
      throw CustomerException(
        'Le ${PhoneNumber.format(e164)} est déjà associé à '
        '${rows.firstWhere((r) => r.id != exceptId).fullName}.',
      );
    }
  }

  Future<void> _record(CustomerRow row) => _outbox.record(
    table: _db.customers.actualTableName,
    entityId: row.id,
    operation: SyncOperation.upsert,
    payload: row.toJson(),
  );

  static LoyaltyEntry _entry(LoyaltyTransactionRow l, OrderRow? o) =>
      LoyaltyEntry(
        id: l.id,
        kind: l.kind,
        points: l.points,
        createdAt: l.createdAt,
        ticketNumber: o?.ticketNumber,
        note: l.note,
      );

  static String _validName(String fullName) {
    final name = fullName.trim();
    if (name.isEmpty) throw const CustomerException('Le nom est obligatoire.');
    if (name.length > 120) {
      throw const CustomerException('Nom trop long (120 caractères au plus).');
    }
    return name;
  }

  static String _validPhone(String phone) {
    final e164 = PhoneNumber.normalize(phone);
    if (e164 == null) {
      throw const CustomerException(
        'Numéro invalide : 9 chiffres commençant par 6 ou 2 (ex. 6 99 12 34 56).',
      );
    }
    return e164;
  }

  static String? _blankToNull(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}
