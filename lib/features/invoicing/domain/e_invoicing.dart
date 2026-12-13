import 'package:meta/meta.dart';

/// État d'une facture vis-à-vis de la plateforme DGI. Stocké par nom.
enum EInvoiceStatus {
  /// En attente de transmission (hors ligne, ou plateforme pas encore
  /// ouverte).
  queued('En attente'),

  /// Acceptée par la plateforme (référence fournie).
  accepted('Transmise'),

  /// Refusée par la plateforme : à examiner, pas de renvoi automatique.
  rejected('Refusée');

  EInvoiceStatus(this.label);

  final String label;
}

/// Réponse de la plateforme à une transmission.
@immutable
sealed class EInvoiceResult {
  const EInvoiceResult();
}

final class EInvoiceAccepted extends EInvoiceResult {
  const EInvoiceAccepted(this.reference);

  final String reference;
}

final class EInvoiceRejected extends EInvoiceResult {
  const EInvoiceRejected(this.reason);

  final String reason;
}

/// Échec temporaire (réseau, plateforme indisponible) : on réessaiera.
final class EInvoiceRetryLater extends EInvoiceResult {
  const EInvoiceRetryLater(this.reason);

  final String reason;
}

/// Plateforme de facturation électronique de la DGI.
///
/// La loi de finances 2026 impose la transmission en temps réel, mais
/// l'arrêté d'application (format, API, agrément) n'est pas publié :
/// l'implémentation réelle se branchera ici sans toucher au reste.
/// `payload` est le contenu canonique de la facture (`InvoiceDocument`).
abstract interface class EInvoicingGateway {
  Future<EInvoiceResult> submit({
    required String invoiceNumber,
    required String contentHash,
    required Map<String, Object?> payload,
  });
}

/// Passerelle par défaut tant que la DGI n'a pas ouvert sa plateforme :
/// les factures restent en file d'attente, rien n'est perdu.
class PendingRegulationGateway implements EInvoicingGateway {
  const PendingRegulationGateway();

  @override
  Future<EInvoiceResult> submit({
    required String invoiceNumber,
    required String contentHash,
    required Map<String, Object?> payload,
  }) async => const EInvoiceRetryLater(
    'Plateforme DGI pas encore disponible (arrêté non publié).',
  );
}

/// Passerelle factice pour les tests et les démonstrations.
class MockEInvoicingGateway implements EInvoicingGateway {
  MockEInvoicingGateway({this.online = true});

  bool online;
  final List<String> submitted = [];

  @override
  Future<EInvoiceResult> submit({
    required String invoiceNumber,
    required String contentHash,
    required Map<String, Object?> payload,
  }) async {
    if (!online) return const EInvoiceRetryLater('Hors ligne');
    submitted.add(invoiceNumber);
    return EInvoiceAccepted('DGI-MOCK-$invoiceNumber');
  }
}
