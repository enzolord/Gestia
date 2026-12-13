import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/audit/data/audit_log.dart';
import 'package:gestia/features/audit/domain/audit_chain.dart';
import 'package:gestia/features/invoicing/presentation/invoicing_providers.dart';
import 'package:gestia/features/reports/data/drift_hotel_report_repository.dart';
import 'package:gestia/features/reports/data/drift_report_repository.dart';
import 'package:gestia/features/reports/domain/hotel_report.dart';
import 'package:gestia/features/reports/domain/remote_monitoring.dart';
import 'package:gestia/features/reports/domain/sales_report.dart';

final reportRepositoryProvider = Provider<DriftReportRepository>(
  (ref) => DriftReportRepository(ref.watch(databaseProvider)),
);

final StreamProviderFamily<SalesReport, ReportPeriod> salesReportProvider =
    StreamProvider.family<SalesReport, ReportPeriod>((ref, period) {
      final (from, to) = period.range(ref.watch(clockProvider).now());
      return ref.watch(reportRepositoryProvider).watch(from, to);
    });

final auditLogProvider = FutureProvider<AuditLog>((ref) async {
  return AuditLog(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final auditEntriesProvider = StreamProvider<List<AuditEntryRow>>((ref) async* {
  final log = await ref.watch(auditLogProvider.future);
  yield* log.watchRecent();
});

/// Vérification complète, relancée à chaque nouvelle entrée.
final auditVerificationProvider = FutureProvider<AuditVerification>((
  ref,
) async {
  await ref.watch(auditEntriesProvider.future);
  final log = await ref.watch(auditLogProvider.future);
  return await log.verify();
});

final invoiceIssuesProvider = FutureProvider<List<String>>((ref) async {
  await ref.watch(issuedInvoicesProvider.future);
  final repository = await ref.watch(invoiceRepositoryProvider.future);
  return await repository.verifyInvoices();
});

// --- Suivi à distance -------------------------------------------------------

/// Cloud simulé tant que l'hébergement n'est pas choisi (APDP).
final cloudReportGatewayProvider = Provider<CloudReportGateway>(
  (ref) => InMemoryCloudReportGateway(),
);

final internetProbeProvider = Provider<InternetProbe>(
  (ref) => StaticInternetProbe(),
);

final remoteMonitoringProvider = Provider<RemoteMonitoringService>(
  (ref) => RemoteMonitoringService(
    gateway: ref.watch(cloudReportGatewayProvider),
    probe: ref.watch(internetProbeProvider),
  ),
);

/// Clé du restaurant côté cloud : son NIU, ou `demo` tant qu'il n'est pas
/// renseigné.
final restaurantKeyProvider = FutureProvider<String>((ref) async {
  final profile = await ref.watch(businessProfileProvider.future);
  return profile?.niu ?? 'demo';
});

/// Instantané du jour tel qu'il sera publié au propriétaire.
final ownerSnapshotProvider = FutureProvider<OwnerSnapshot>((ref) async {
  final report = await ref.watch(
    salesReportProvider(ReportPeriod.today).future,
  );
  final audit = await ref.watch(auditVerificationProvider.future);
  final invoiceIssues = await ref.watch(invoiceIssuesProvider.future);
  final profile = await ref.watch(businessProfileProvider.future);
  return OwnerSnapshot(
    restaurantName: profile?.tradeName ?? profile?.legalName ?? 'Restaurant',
    publishedAt: ref.read(clockProvider).now(),
    report: report,
    auditIntact: audit.isIntact,
    auditEntries: audit.entryCount,
    invoiceIssues: invoiceIssues.length,
  );
});

// --- Hôtel ------------------------------------------------------------------

final hotelReportRepositoryProvider = Provider<DriftHotelReportRepository>(
  (ref) => DriftHotelReportRepository(ref.watch(databaseProvider)),
);

final StreamProviderFamily<HotelReport, ReportPeriod> hotelReportProvider =
    StreamProvider.family<HotelReport, ReportPeriod>((ref, period) {
      final (from, to) = period.range(ref.watch(clockProvider).now());
      return ref.watch(hotelReportRepositoryProvider).watch(from, to);
    });
