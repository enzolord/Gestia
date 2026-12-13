import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/payments/domain/cameroon_phone.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';

void main() {
  group('normalize', () {
    test('accepte les écritures courantes', () {
      for (final input in [
        '677123456',
        '6 77 12 34 56',
        '+237 677-12-34-56',
        '00237677123456',
        '237677123456',
      ]) {
        expect(CameroonPhone.normalize(input), '+237677123456', reason: input);
      }
    });

    test('refuse ce qui n’est pas un mobile camerounais', () {
      for (final input in [
        '',
        '22212345',
        '222123456',
        '67712345a',
        '+33612345678',
      ]) {
        expect(CameroonPhone.normalize(input), isNull, reason: input);
      }
    });
  });

  test('devine l’opérateur d’après le préfixe', () {
    expect(CameroonPhone.operatorOf('677123456'), MobileMoneyOperator.mtnMomo);
    expect(CameroonPhone.operatorOf('651123456'), MobileMoneyOperator.mtnMomo);
    expect(CameroonPhone.operatorOf('681123456'), MobileMoneyOperator.mtnMomo);
    expect(
      CameroonPhone.operatorOf('699123456'),
      MobileMoneyOperator.orangeMoney,
    );
    expect(
      CameroonPhone.operatorOf('656123456'),
      MobileMoneyOperator.orangeMoney,
    );
    expect(
      CameroonPhone.operatorOf('686123456'),
      MobileMoneyOperator.orangeMoney,
    );
    expect(CameroonPhone.operatorOf('662123456'), isNull);
  });

  test('formate pour l’affichage', () {
    expect(CameroonPhone.format('+237677123456'), '+237 6 77 12 34 56');
  });
}
