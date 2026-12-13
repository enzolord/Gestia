/// Numéros de téléphone camerounais (+237, 9 chiffres).
abstract final class PhoneNumber {
  static final _national = RegExp(r'^[26]\d{8}$');

  /// Normalise une saisie libre au format E.164 (`+2376XXXXXXXX`).
  ///
  /// Accepte espaces, tirets, points, parenthèses et les préfixes `+237`,
  /// `00237` ou `237`. Renvoie `null` si le numéro n'est pas un numéro
  /// camerounais valide (mobile en 6, fixe en 2).
  static String? normalize(String input) {
    var digits = input.replaceAll(RegExp(r'[\s\-.()]'), '');
    if (digits.startsWith('+')) {
      digits = digits.substring(1);
    } else if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }
    if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
    if (digits.length == 12 && digits.startsWith('237')) {
      digits = digits.substring(3);
    }
    return _national.hasMatch(digits) ? '+237$digits' : null;
  }

  /// Affichage lisible : `+237 6 99 12 34 56`.
  static String format(String e164) {
    if (!e164.startsWith('+237') || e164.length != 13) return e164;
    final n = e164.substring(4);
    return '+237 ${n[0]} ${n.substring(1, 3)} ${n.substring(3, 5)} '
        '${n.substring(5, 7)} ${n.substring(7)}';
  }
}
