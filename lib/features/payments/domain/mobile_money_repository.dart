import 'package:gestia/features/payments/domain/mobile_money.dart';

/// Encaissement Mobile Money d'un ticket.
///
/// Chaque paiement est rattaché à un ticket : le ticket ne passe « payé »
/// qu'une fois le paiement confirmé par l'opérateur, ou saisi avec sa
/// référence (vérifiée ensuite par [reconcile]). Les erreurs métier sont
/// des `PosException`.
abstract interface class MobileMoneyRepository {
  /// Envoie une demande de paiement du total du ticket au [phone] du client.
  Future<MobileMoneyTransaction> requestPayment(
    String orderId, {
    required MobileMoneyOperator operator,
    required String phone,
  });

  /// Interroge l'opérateur ; encaisse le ticket si le client a validé.
  Future<MobileMoneyTransaction> refresh(String transactionId);

  /// Abandonne une demande en attente (le client n'a pas validé).
  Future<MobileMoneyTransaction> cancelRequest(String transactionId);

  /// Encaisse le ticket avec la référence du SMS de confirmation, sans
  /// Internet. La référence sera vérifiée par [reconcile].
  Future<MobileMoneyTransaction> confirmManually(
    String orderId, {
    required MobileMoneyOperator operator,
    required String reference,
    String? phone,
  });

  /// Vérifie auprès des opérateurs les demandes en attente et les
  /// références saisies hors ligne.
  Future<ReconciliationReport> reconcile();

  /// Contrôle du gérant sur le téléphone marchand, pour une référence
  /// saisie hors ligne : [received] la confirme, sinon elle passe refusée
  /// (le ticket reste signalé). Inscrit au journal d'audit.
  Future<MobileMoneyTransaction> verifyByHand(
    String transactionId, {
    required bool received,
    String? note,
  });

  Stream<MobileMoneyTransaction?> watchTransaction(String transactionId);

  /// Transactions à surveiller : références à vérifier ou refusées.
  Stream<List<MobileMoneyTransaction>> watchNeedingAttention();
}
