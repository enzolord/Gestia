import 'package:gestia/features/pos/domain/order_enums.dart';

/// Libellés des moyens de paiement (tickets, factures, rapports).
extension PaymentMethodLabel on PaymentMethod {
  String get label => switch (this) {
    PaymentMethod.cash => 'Espèces',
    PaymentMethod.mtnMobileMoney => 'MTN MoMo',
    PaymentMethod.orangeMoney => 'Orange Money',
    PaymentMethod.card => 'Carte',
    PaymentMethod.loyalty => 'Points fidélité',
    PaymentMethod.roomCharge => 'Sur la chambre',
  };
}
