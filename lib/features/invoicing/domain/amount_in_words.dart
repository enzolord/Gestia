/// Montant en toutes lettres, en français (orthographe traditionnelle),
/// pour la mention « Arrêtée la présente facture à la somme de ... ».
///
/// `15500` → `quinze mille cinq cents`.
String frenchNumberInWords(int value) {
  if (value < 0) return 'moins ${frenchNumberInWords(-value)}';
  if (value == 0) return 'zéro';
  final parts = <String>[];
  var rest = value;
  const scales = [(1000000000, 'milliard'), (1000000, 'million')];
  for (final (size, name) in scales) {
    final count = rest ~/ size;
    if (count > 0) {
      parts.add(
        '${_below1000(count, final_: false)} $name${count > 1 ? 's' : ''}',
      );
      rest %= size;
    }
  }
  final thousands = rest ~/ 1000;
  if (thousands > 0) {
    parts.add(
      thousands == 1
          ? 'mille'
          : '${_below1000(thousands, final_: false)} mille',
    );
    rest %= 1000;
  }
  if (rest > 0) parts.add(_below1000(rest, final_: true));
  return parts.join(' ');
}

const _units = [
  '',
  'un',
  'deux',
  'trois',
  'quatre',
  'cinq',
  'six',
  'sept',
  'huit',
  'neuf',
  'dix',
  'onze',
  'douze',
  'treize',
  'quatorze',
  'quinze',
  'seize',
  'dix-sept',
  'dix-huit',
  'dix-neuf',
];

const _tens = ['', '', 'vingt', 'trente', 'quarante', 'cinquante', 'soixante'];

/// [final_] : le nombre termine le montant (« quatre-vingts », « deux
/// cents » prennent alors un s ; pas devant « mille »).
String _below1000(int n, {required bool final_}) {
  final hundreds = n ~/ 100;
  final rest = n % 100;
  final words = <String>[];
  if (hundreds > 0) {
    if (hundreds == 1) {
      words.add('cent');
    } else {
      words.add('${_units[hundreds]} cent${rest == 0 && final_ ? 's' : ''}');
    }
  }
  if (rest > 0) words.add(_below100(rest, final_: final_));
  return words.join(' ');
}

String _below100(int n, {required bool final_}) {
  if (n < 20) return _units[n];
  final ten = n ~/ 10;
  final unit = n % 10;
  if (ten == 7 || ten == 9) {
    final base = ten == 7 ? 'soixante' : 'quatre-vingt';
    final sep = ten == 7 && unit == 1 ? ' et ' : '-';
    return '$base$sep${_units[10 + unit]}';
  }
  if (ten == 8) {
    return unit == 0
        ? 'quatre-vingt${final_ ? 's' : ''}'
        : 'quatre-vingt-${_units[unit]}';
  }
  if (unit == 0) return _tens[ten];
  if (unit == 1) return '${_tens[ten]} et un';
  return '${_tens[ten]}-${_units[unit]}';
}
