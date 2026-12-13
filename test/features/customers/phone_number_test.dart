import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';

void main() {
  test('normalise les saisies camerounaises au format E.164', () {
    for (final input in [
      '699123456',
      '6 99 12 34 56',
      '+237 699 12 34 56',
      '00237699123456',
      '237-699-12-34-56',
      '(+237) 699.12.34.56',
    ]) {
      expect(PhoneNumber.normalize(input), '+237699123456', reason: input);
    }
    expect(PhoneNumber.normalize('222 23 45 67'), '+237222234567');
  });

  test('refuse les numéros invalides', () {
    for (final input in [
      '',
      '12345',
      '599123456',
      '+33612345678',
      '6991234a6',
    ]) {
      expect(PhoneNumber.normalize(input), isNull, reason: input);
    }
  });

  test('formate pour l’affichage', () {
    expect(PhoneNumber.format('+237699123456'), '+237 6 99 12 34 56');
    expect(PhoneNumber.format('autre'), 'autre');
  });
}
