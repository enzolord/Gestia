import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/closing/data/drift_closing_repository.dart';
import 'package:gestia/features/closing/domain/z_report.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';

final closingRepositoryProvider = FutureProvider<DriftClosingRepository>((
  ref,
) async {
  return DriftClosingRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final zReportsProvider = StreamProvider<List<ClosedZReport>>((ref) async* {
  final repository = await ref.watch(closingRepositoryProvider.future);
  yield* repository.watchReports();
});

/// Rapport X : la clôture en cours, recalculée à chaque vente ou avoir.
final pendingZReportProvider = StreamProvider<ZReportDocument>((ref) async* {
  final db = ref.watch(databaseProvider);
  final repository = await ref.watch(closingRepositoryProvider.future);
  yield await repository.preview();
  yield* db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          db.orders,
          db.payments,
          db.creditNotes,
          db.reservationPayments,
          db.zReports,
        ]),
      )
      .asyncMap((_) => repository.preview());
});

/// Personnel autorisé à clôturer.
final zReportStaffProvider = StreamProvider<List<StaffMemberRow>>((ref) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchWithRoles(StaffPermissions.zReport);
});
