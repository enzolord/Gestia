import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';

/// Encaissement manuel, sans agrégateur : aucune demande ne part vers le
/// client et aucune référence n'est vérifiée automatiquement. Les
/// références saisies restent « à vérifier » jusqu'au contrôle du gérant
/// sur le téléphone marchand (`MobileMoneyRepository.verifyByHand`).
class ManualMobileMoneyGateway implements MobileMoneyGateway {
  const ManualMobileMoneyGateway();

  @override
  Future<String> requestPayment({
    required MobileMoneyOperator operator,
    required String phone,
    required int amountXaf,
    required String externalId,
    required String description,
  }) async => throw const MobileMoneyRequestRefused(
    'la caisse est en mode manuel ; faites payer par USSD et saisissez la '
    'référence du SMS.',
  );

  @override
  Future<GatewayStatus> status({
    required MobileMoneyOperator operator,
    required String providerReference,
  }) async => const GatewayStatus.pending();

  @override
  Future<GatewayStatus> verifyReference({
    required MobileMoneyOperator operator,
    required String reference,
    required int amountXaf,
  }) async => const GatewayStatus.pending();
}
