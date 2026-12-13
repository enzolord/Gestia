import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:meta/meta.dart';

/// Opérateurs Mobile Money pris en charge au Cameroun.
enum MobileMoneyOperator {
  orangeMoney('Orange Money', '#150#'),
  mtnMomo('MTN MoMo', '*126#');

  MobileMoneyOperator(this.label, this.ussd);

  final String label;

  /// Code USSD que le client compose pour valider ou consulter un paiement.
  final String ussd;

  PaymentMethod get paymentMethod => switch (this) {
    MobileMoneyOperator.orangeMoney => PaymentMethod.orangeMoney,
    MobileMoneyOperator.mtnMomo => PaymentMethod.mtnMobileMoney,
  };
}

/// Mode d'encaissement Mobile Money.
enum MobileMoneyMode {
  /// La caisse envoie une demande de paiement sur le téléphone du client,
  /// qui la valide avec son code secret. Nécessite Internet.
  push,

  /// Le client a payé par USSD (sans Internet côté restaurant) ; la caisse
  /// saisit la référence du SMS de confirmation, vérifiée plus tard.
  manual,
}

/// Cycle de vie d'une transaction Mobile Money.
enum MobileMoneyStatus {
  /// Demande envoyée, en attente de validation par le client.
  pending,

  /// Paiement confirmé par l'opérateur ; le ticket est payé.
  successful,

  /// Refusé, expiré ou annulé ; le ticket reste ouvert.
  failed,

  /// Référence saisie hors ligne ; le ticket est payé mais la référence
  /// doit encore être vérifiée auprès de l'opérateur.
  toReconcile,

  /// Référence inconnue de l'opérateur ou montant différent : alerte pour
  /// le responsable.
  rejected;

  /// Paiement compté dans le ticket (encaissé ou en cours de vérification).
  bool get settled =>
      this == successful || this == toReconcile || this == rejected;
}

/// Transaction Mobile Money, toujours rattachée à un ticket.
@immutable
class MobileMoneyTransaction {
  const MobileMoneyTransaction({
    required this.id,
    required this.orderId,
    required this.operator,
    required this.mode,
    required this.status,
    required this.amountXaf,
    required this.createdAt,
    this.phone,
    this.providerReference,
    this.failureReason,
    this.paymentId,
    this.resolvedAt,
  });

  final String id;
  final String orderId;
  final MobileMoneyOperator operator;
  final MobileMoneyMode mode;
  final MobileMoneyStatus status;
  final int amountXaf;
  final DateTime createdAt;

  /// Numéro du client au format E.164 (`+2376XXXXXXXX`).
  final String? phone;

  /// Référence de la transaction chez l'opérateur.
  final String? providerReference;
  final String? failureReason;

  /// Paiement créé dans le ticket une fois la transaction encaissée.
  final String? paymentId;
  final DateTime? resolvedAt;
}

/// Résultat d'un rapprochement avec les opérateurs.
@immutable
class ReconciliationReport {
  const ReconciliationReport({
    this.confirmed = 0,
    this.rejected = 0,
    this.failed = 0,
    this.unreachable = 0,
  });

  /// Paiements confirmés par l'opérateur.
  final int confirmed;

  /// Références manuelles refusées par l'opérateur (alerte).
  final int rejected;

  /// Demandes refusées ou expirées côté client.
  final int failed;

  /// Transactions non vérifiées faute de réseau.
  final int unreachable;
}
