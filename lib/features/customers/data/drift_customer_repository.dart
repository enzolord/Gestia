import 'package:drift/drift.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/database/tables/system_tables.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/domain/customer.dart';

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

  @override
  Future<Customer> create({
    required String fullName,
    String? phone,
    String? notes,
  }) {
    final now = _clock.now();
    final row = CustomersCompanion.insert(
      id: _ids.newId(),
      fullName: fullName.trim(),
      phone: Value(phone),
      notes: Value(notes),
      createdAt: now,
      updatedAt: now,
      originDeviceId: _deviceId,
    );
    return _db.transaction(() async {
      final inserted = await _db.into(_db.customers).insertReturning(row);
      await OutboxRecorder(_db, _clock).record(
        table: _db.customers.actualTableName,
        entityId: inserted.id,
        operation: SyncOperation.upsert,
        payload: inserted.toJson(),
      );
      return _toDomain(inserted);
    });
  }

  @override
  Future<Customer?> findByPhone(String phone) async {
    final row =
        await (_db.select(_db.customers)
              ..where((t) => t.phone.equals(phone) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Stream<List<Customer>> watchAll() {
    final query = _db.select(_db.customers)
      ..where((t) => t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.asc(t.fullName)]);
    return query.watch().map((rows) => rows.map(_toDomain).toList());
  }

  Customer _toDomain(CustomerRow row) => Customer(
    id: row.id,
    fullName: row.fullName,
    phone: row.phone,
    notes: row.notes,
    loyaltyPoints: row.loyaltyPoints,
  );
}
