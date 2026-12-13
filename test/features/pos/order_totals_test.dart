import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/pos/domain/order_totals.dart';

void main() {
  test('additionne les sous-totaux en francs CFA entiers', () {
    final total = OrderTotals.totalXaf(const [
      PricedLine(unitPriceXaf: 2500, quantity: 2),
      PricedLine(unitPriceXaf: 600, quantity: 3),
    ]);
    expect(total, 6800);
  });

  test('une commande vide vaut zéro', () {
    expect(OrderTotals.totalXaf(const []), 0);
  });

  test('calcule la monnaie à rendre', () {
    expect(OrderTotals.changeDueXaf(totalXaf: 6800, receivedXaf: 10000), 3200);
    expect(OrderTotals.changeDueXaf(totalXaf: 6800, receivedXaf: 5000), -1800);
  });

  test('formate un numéro de ticket préfixé par l’appareil', () {
    expect(
      OrderTotals.ticketNumber(devicePrefix: 'C1', sequence: 42),
      'C1-0042',
    );
  });
}
