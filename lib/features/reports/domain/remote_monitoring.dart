import 'package:gestia/features/reports/domain/sales_report.dart';
import 'package:meta/meta.dart';

/// Ce que le propriétaire voit à distance : rapport du jour et santé du
/// contrôle anti-fraude, publiés par la caisse quand Internet est là.
@immutable
class OwnerSnapshot {
  const OwnerSnapshot({
    required this.restaurantName,
    required this.publishedAt,
    required this.report,
    required this.auditIntact,
    required this.auditEntries,
    required this.invoiceIssues,
  });

  factory OwnerSnapshot.fromJson(Map<String, Object?> j) => OwnerSnapshot(
    restaurantName: j['restaurantName']! as String,
    publishedAt: DateTime.parse(j['publishedAt']! as String),
    report: SalesReport.fromJson((j['report']! as Map).cast<String, Object?>()),
    auditIntact: j['auditIntact']! as bool,
    auditEntries: j['auditEntries']! as int,
    invoiceIssues: j['invoiceIssues']! as int,
  );

  final String restaurantName;
  final DateTime publishedAt;
  final SalesReport report;
  final bool auditIntact;
  final int auditEntries;

  /// Factures dont la numérotation ou le scellé est en défaut.
  final int invoiceIssues;

  Map<String, Object?> toJson() => {
    'restaurantName': restaurantName,
    'publishedAt': publishedAt.toUtc().toIso8601String(),
    'report': report.toJson(),
    'auditIntact': auditIntact,
    'auditEntries': auditEntries,
    'invoiceIssues': invoiceIssues,
  };
}

/// Accès Internet (distinct du réseau local du restaurant).
abstract interface class InternetProbe {
  Future<bool> isOnline();
}

/// Service cloud de suivi à distance. Aucune clé ni serveur réel en V1 :
/// l'implémentation (hébergée au Cameroun ou autorisée par l'APDP) se
/// branche ici.
abstract interface class CloudReportGateway {
  Future<void> publish(String restaurantKey, Map<String, Object?> snapshot);
  Future<Map<String, Object?>?> fetchLatest(String restaurantKey);
}

/// Cloud simulé en mémoire (démonstrations et tests).
class InMemoryCloudReportGateway implements CloudReportGateway {
  final Map<String, Map<String, Object?>> _store = {};

  @override
  Future<void> publish(
    String restaurantKey,
    Map<String, Object?> snapshot,
  ) async => _store[restaurantKey] = snapshot;

  @override
  Future<Map<String, Object?>?> fetchLatest(String restaurantKey) async =>
      _store[restaurantKey];
}

class StaticInternetProbe implements InternetProbe {
  StaticInternetProbe({this.online = true});

  bool online;

  @override
  Future<bool> isOnline() async => online;
}

enum PublishOutcome { published, offline, failed }

/// Publie l'instantané quand Internet est disponible ; sinon ne fait rien
/// (la caisse reste pleinement utilisable hors ligne).
class RemoteMonitoringService {
  RemoteMonitoringService({required this.gateway, required this.probe});

  final CloudReportGateway gateway;
  final InternetProbe probe;

  Future<PublishOutcome> publish(
    String restaurantKey,
    OwnerSnapshot snapshot,
  ) async {
    if (!await probe.isOnline()) return PublishOutcome.offline;
    try {
      await gateway.publish(restaurantKey, snapshot.toJson());
      return PublishOutcome.published;
    } on Exception {
      return PublishOutcome.failed;
    }
  }

  /// Dernier instantané publié, tel que le voit le propriétaire à distance.
  Future<OwnerSnapshot?> fetchLatest(String restaurantKey) async {
    if (!await probe.isOnline()) return null;
    final json = await gateway.fetchLatest(restaurantKey);
    return json == null ? null : OwnerSnapshot.fromJson(json);
  }
}
