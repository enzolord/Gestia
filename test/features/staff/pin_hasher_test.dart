import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/pin_lockout.dart';

void main() {
  const hasher = PinHasher(iterations: 1000);

  group('PinHasher', () {
    test('vérifie le bon PIN et refuse les autres', () {
      final stored = hasher.hash('2580');
      expect(stored, startsWith(r'pbkdf2-sha256$1000$'));
      expect(stored, isNot(contains('2580')));
      expect(hasher.verify('2580', stored), isTrue);
      expect(hasher.verify('2581', stored), isFalse);
      expect(hasher.verify('', stored), isFalse);
    });

    test('sel aléatoire : deux empreintes du même PIN diffèrent', () {
      expect(hasher.hash('2580'), isNot(hasher.hash('2580')));
    });

    test('vérifie avec les itérations enregistrées dans l’empreinte', () {
      final stored = const PinHasher(iterations: 10).hash('7391');
      expect(hasher.verify('7391', stored), isTrue);
    });

    test('compte sans PIN ou empreinte corrompue : jamais valable', () {
      expect(PinHasher.hasPin(PinHasher.noPin), isFalse);
      expect(hasher.verify('2580', PinHasher.noPin), isFalse);
      expect(hasher.verify('2580', r'pbkdf2-sha256$x$a$b'), isFalse);
      expect(hasher.verify('2580', r'pbkdf2-sha256$10$%%%$b'), isFalse);
    });

    test('PBKDF2-HMAC-SHA256 conforme au vecteur RFC 7914', () {
      // RFC 7914 §11 : P = "passwd", S = "salt", c = 1, dkLen = 64.
      // On compare les 32 premiers octets via une empreinte forgée.
      const expected =
          '55ac046e56e3089fec1691c22544b605'
          'f94185216dde0465e68b9d57c20dacbc';
      const salt = 'c2FsdA=='; // "salt"
      final bytes = [
        for (var i = 0; i < expected.length; i += 2)
          int.parse(expected.substring(i, i + 2), radix: 16),
      ];
      final stored = 'pbkdf2-sha256\$1\$$salt\$${base64Encode(bytes)}';
      expect(hasher.verify('passwd', stored), isTrue);
    });
  });

  group('PinPolicy', () {
    test('accepte 4 à 6 chiffres non triviaux', () {
      expect(PinPolicy.validate('2580'), isNull);
      expect(PinPolicy.validate('739152'), isNull);
    });

    test('refuse les formats et codes évidents', () {
      expect(PinPolicy.validate('123'), isNotNull);
      expect(PinPolicy.validate('1234567'), isNotNull);
      expect(PinPolicy.validate('12a4'), isNotNull);
      expect(PinPolicy.validate('0000'), isNotNull);
      expect(PinPolicy.validate('1234'), isNotNull);
      expect(PinPolicy.validate('9876'), isNotNull);
    });
  });

  group('PinLockout', () {
    final now = DateTime.utc(2026, 12, 14, 8);

    test('verrouille après 5 échecs, puis double la durée', () {
      var lockout = const PinLockout();
      for (var i = 0; i < 4; i++) {
        lockout = lockout.registerFailure(now);
        expect(lockout.isLocked(now), isFalse);
      }
      expect(lockout.remainingAttempts, 1);
      lockout = lockout.registerFailure(now);
      expect(lockout.lockedUntil, now.add(const Duration(minutes: 1)));
      final later = now.add(const Duration(minutes: 2));
      expect(lockout.isLocked(later), isFalse);
      lockout = lockout.registerFailure(later);
      expect(lockout.lockedUntil, later.add(const Duration(minutes: 2)));
    });

    test('plafonné à une heure et relu à l’identique', () {
      var lockout = const PinLockout(failures: 30);
      lockout = lockout.registerFailure(now);
      expect(lockout.lockedUntil, now.add(const Duration(hours: 1)));
      final copy = PinLockout.fromJson(lockout.toJson());
      expect(copy.failures, lockout.failures);
      expect(copy.lockedUntil, lockout.lockedUntil);
    });
  });
}
