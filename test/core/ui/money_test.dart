import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/pos/presentation/widgets/cash_payment_dialog.dart';

void main() {
  test('formate les montants XAF par milliers', () {
    expect(formatXaf(0), '0 FCFA');
    expect(formatXaf(600), '600 FCFA');
    expect(formatXaf(6500), '6 500 FCFA');
    expect(formatXaf(1250000), '1 250 000 FCFA');
    expect(formatXaf(-500), '-500 FCFA');
    expect(formatXaf(19500, withCurrency: false), '19 500');
  });

  test('propose l’appoint puis les coupures supérieures', () {
    expect(CashPaymentDialog.suggestions(19500), [19500, 20000]);
    expect(CashPaymentDialog.suggestions(3500), [3500, 4000, 5000, 10000]);
    expect(CashPaymentDialog.suggestions(5000), [5000, 6000, 10000]);
  });
}
