import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Hachage des codes PIN : PBKDF2-HMAC-SHA256 salé.
///
/// Format stocké : `pbkdf2-sha256$itérations$sel$empreinte` (sel et
/// empreinte en base64). Le PIN n'est jamais conservé en clair ; le nombre d'itérations
/// est enregistré avec l'empreinte pour pouvoir l'augmenter plus tard sans
/// invalider les PIN existants.
class PinHasher {
  const PinHasher({this.iterations = defaultIterations, this._random});

  /// Compromis entre résistance et rapidité sur une tablette d'entrée de
  /// gamme (quelques dizaines de millisecondes).
  static const defaultIterations = 20000;

  /// Valeur des comptes sans PIN : ne correspond à aucune empreinte.
  static const noPin = '!';

  static const _scheme = 'pbkdf2-sha256';
  static const _saltLength = 16;
  static const _keyLength = 32;

  final int iterations;
  final Random? _random;

  String hash(String pin) {
    final random = _random ?? Random.secure();
    final salt = Uint8List.fromList([
      for (var i = 0; i < _saltLength; i++) random.nextInt(256),
    ]);
    final key = _pbkdf2(utf8.encode(pin), salt, iterations, _keyLength);
    return [
      _scheme,
      '$iterations',
      base64Encode(salt),
      base64Encode(key),
    ].join(r'$');
  }

  /// Vrai si [pin] correspond à [stored]. Comparaison en temps constant.
  bool verify(String pin, String stored) {
    final parts = stored.split(r'$');
    if (parts.length != 4 || parts[0] != _scheme) return false;
    final rounds = int.tryParse(parts[1]);
    if (rounds == null || rounds < 1) return false;
    final List<int> salt;
    final List<int> expected;
    try {
      salt = base64Decode(parts[2]);
      expected = base64Decode(parts[3]);
    } on FormatException {
      return false;
    }
    final actual = _pbkdf2(utf8.encode(pin), salt, rounds, expected.length);
    var diff = actual.length ^ expected.length;
    for (var i = 0; i < expected.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  }

  /// Vrai si [stored] est une empreinte de PIN (le compte peut se connecter).
  static bool hasPin(String stored) => stored.startsWith('$_scheme\$');

  static List<int> _pbkdf2(
    List<int> password,
    List<int> salt,
    int rounds,
    int length,
  ) {
    final hmac = Hmac(sha256, password);
    final out = <int>[];
    for (var block = 1; out.length < length; block++) {
      final first = hmac.convert([
        ...salt,
        (block >> 24) & 0xff,
        (block >> 16) & 0xff,
        (block >> 8) & 0xff,
        block & 0xff,
      ]).bytes;
      final acc = Uint8List.fromList(first);
      var u = first;
      for (var i = 1; i < rounds; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < acc.length; j++) {
          acc[j] ^= u[j];
        }
      }
      out.addAll(acc);
    }
    return out.sublist(0, length);
  }
}

/// Règles d'un code PIN : 4 à 6 chiffres, ni répétitif ni suite évidente.
abstract final class PinPolicy {
  static const minLength = 4;
  static const maxLength = 6;

  /// Message d'erreur à afficher, ou `null` si le PIN est acceptable.
  static String? validate(String pin) {
    if (!RegExp(r'^\d+$').hasMatch(pin)) {
      return 'Le code PIN ne contient que des chiffres.';
    }
    if (pin.length < minLength || pin.length > maxLength) {
      return 'Le code PIN fait de $minLength à $maxLength chiffres.';
    }
    if (pin.split('').toSet().length == 1) {
      return 'Code trop simple : évitez les chiffres identiques.';
    }
    final digits = pin.codeUnits;
    var up = true;
    var down = true;
    for (var i = 1; i < digits.length; i++) {
      if (digits[i] - digits[i - 1] != 1) up = false;
      if (digits[i - 1] - digits[i] != 1) down = false;
    }
    if (up || down) {
      return 'Code trop simple : évitez les suites (1234, 9876…).';
    }
    return null;
  }
}
