import 'package:gestia/features/payments/domain/mobile_money.dart';

/// Numéros mobiles camerounais (plan de numérotation à 9 chiffres).
abstract final class CameroonPhone {
  static const countryCode = '237';

  /// Normalise une saisie libre (`6 77 12 34 56`, `00237677123456`,
  /// `+237 677-12-34-56`) au format E.164 `+2376XXXXXXXX`. Renvoie `null`
  /// si ce n'est pas un numéro mobile camerounais.
  static String? normalize(String input) {
    var digits = input.replaceAll(RegExp(r'[\s\-.()]'), '');
    if (digits.startsWith('+')) digits = digits.substring(1);
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
    if (digits.length == 12 && digits.startsWith(countryCode)) {
      digits = digits.substring(3);
    }
    if (digits.length != 9 || !digits.startsWith('6')) return null;
    return '+$countryCode$digits';
  }

  /// Opérateur Mobile Money probable d'après le préfixe, ou `null`
  /// (autre opérateur, ou numéro porté : la caisse laisse alors choisir).
  static MobileMoneyOperator? operatorOf(String input) {
    final e164 = normalize(input);
    if (e164 == null) return null;
    final local = e164.substring(4);
    final two = int.parse(local.substring(0, 2));
    final three = int.parse(local.substring(0, 3));
    if (two == 67 ||
        (three >= 650 && three <= 654) ||
        (three >= 680 && three <= 684)) {
      return MobileMoneyOperator.mtnMomo;
    }
    if (two == 69 ||
        (three >= 655 && three <= 659) ||
        (three >= 685 && three <= 689)) {
      return MobileMoneyOperator.orangeMoney;
    }
    return null;
  }

  /// Affichage lisible : `+237 6 77 12 34 56`.
  static String format(String e164) {
    final local = e164.startsWith('+$countryCode') ? e164.substring(4) : e164;
    if (local.length != 9) return e164;
    return '+$countryCode ${local[0]} ${local.substring(1, 3)} '
        '${local.substring(3, 5)} ${local.substring(5, 7)} '
        '${local.substring(7)}';
  }
}
