import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';

/// Opérateur simulé, sans réseau ni identifiants : démonstration,
/// formation du personnel et tests.
///
/// Règles de la simulation :
/// - un numéro qui se termine par `0` refuse la demande (solde insuffisant) ;
/// - les autres demandes sont validées par le client au bout de
///   [checksBeforeConfirmation] consultations ;
/// - une référence saisie à la main est acceptée si elle a été déclarée par
///   [recordCustomerPayment] avec le bon montant, ou, quand
///   [acceptUnknownReferences] est vrai, si elle compte au moins 8
///   caractères.
class SandboxMobileMoneyGateway implements MobileMoneyGateway {
  SandboxMobileMoneyGateway({
    this.checksBeforeConfirmation = 1,
    this.acceptUnknownReferences = true,
  });

  final int checksBeforeConfirmation;
  final bool acceptUnknownReferences;

  /// `false` simule une coupure d'Internet.
  bool online = true;

  final _requests = <String, _SandboxRequest>{};
  final _customerPayments = <String, int>{};
  var _sequence = 0;

  /// Déclare un paiement fait par USSD (référence du SMS reçu).
  void recordCustomerPayment(String reference, int amountXaf) =>
      _customerPayments[reference] = amountXaf;

  void _ensureOnline() {
    if (!online) throw const MobileMoneyUnavailable('Pas de connexion.');
  }

  @override
  Future<String> requestPayment({
    required MobileMoneyOperator operator,
    required String phone,
    required int amountXaf,
    required String externalId,
    required String description,
  }) async {
    _ensureOnline();
    final existing = _requests.entries
        .where((e) => e.value.externalId == externalId)
        .firstOrNull;
    if (existing != null) return existing.key;
    final prefix = operator == MobileMoneyOperator.orangeMoney ? 'MP' : 'MM';
    final reference = '$prefix${(++_sequence).toString().padLeft(8, '0')}';
    _requests[reference] = _SandboxRequest(
      externalId: externalId,
      refused: phone.endsWith('0'),
    );
    return reference;
  }

  @override
  Future<GatewayStatus> status({
    required MobileMoneyOperator operator,
    required String providerReference,
  }) async {
    _ensureOnline();
    final request = _requests[providerReference];
    if (request == null) {
      return const GatewayStatus.failed('Transaction inconnue.');
    }
    if (request.refused) {
      return const GatewayStatus.failed('Solde insuffisant.');
    }
    request.checks++;
    return request.checks >= checksBeforeConfirmation
        ? const GatewayStatus.successful()
        : const GatewayStatus.pending();
  }

  @override
  Future<GatewayStatus> verifyReference({
    required MobileMoneyOperator operator,
    required String reference,
    required int amountXaf,
  }) async {
    _ensureOnline();
    final known = _customerPayments[reference];
    if (known != null) {
      return known == amountXaf
          ? const GatewayStatus.successful()
          : GatewayStatus.failed(
              'Montant reçu ($known FCFA) différent du ticket.',
            );
    }
    if (acceptUnknownReferences && reference.length >= 8) {
      return const GatewayStatus.successful();
    }
    return const GatewayStatus.failed('Référence inconnue de l’opérateur.');
  }
}

class _SandboxRequest {
  _SandboxRequest({required this.externalId, required this.refused});

  final String externalId;
  final bool refused;
  int checks = 0;
}
