import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:meta/meta.dart';

/// Opérateur injoignable (pas d'Internet, API en panne, délai dépassé).
/// La transaction reste en l'état et sera réessayée.
@immutable
class MobileMoneyUnavailable implements Exception {
  const MobileMoneyUnavailable([this.message = 'Opérateur injoignable.']);

  final String message;

  @override
  String toString() => message;
}

/// L'opérateur (ou l'agrégateur) refuse la demande : numéro invalide,
/// réseau indisponible pour ce compte, clé refusée… Contrairement à
/// [MobileMoneyUnavailable], réessayer à l'identique ne servirait à rien.
@immutable
class MobileMoneyRequestRefused implements Exception {
  const MobileMoneyRequestRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Réponse de l'opérateur sur une transaction.
enum GatewayOutcome { pending, successful, failed }

@immutable
class GatewayStatus {
  const GatewayStatus(this.outcome, {this.reason});

  const GatewayStatus.pending() : this(GatewayOutcome.pending);
  const GatewayStatus.successful() : this(GatewayOutcome.successful);
  const GatewayStatus.failed(String reason)
    : this(GatewayOutcome.failed, reason: reason);

  final GatewayOutcome outcome;
  final String? reason;
}

/// Accès aux API des opérateurs (MTN MoMo Collection, Orange Money).
///
/// Les implémentations réelles lisent leurs identifiants dans la
/// configuration de l'appareil serveur, jamais dans le code. Toute erreur
/// réseau est signalée par [MobileMoneyUnavailable].
abstract interface class MobileMoneyGateway {
  /// Envoie une demande de paiement sur le téléphone du client ; renvoie la
  /// référence de la transaction chez l'opérateur.
  ///
  /// [externalId] (identifiant de la transaction Gestia) rend la demande
  /// idempotente et permet de la retrouver côté opérateur.
  Future<String> requestPayment({
    required MobileMoneyOperator operator,
    required String phone,
    required int amountXaf,
    required String externalId,
    required String description,
  });

  /// État d'une demande envoyée par [requestPayment].
  Future<GatewayStatus> status({
    required MobileMoneyOperator operator,
    required String providerReference,
  });

  /// Vérifie qu'une référence saisie à la main correspond à un paiement
  /// reçu du [amountXaf] attendu.
  Future<GatewayStatus> verifyReference({
    required MobileMoneyOperator operator,
    required String reference,
    required int amountXaf,
  });
}
