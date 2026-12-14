import 'dart:convert';

import 'package:meta/meta.dart';

/// Compteur d'échecs de PIN d'un membre sur cet appareil.
///
/// Après [maxAttempts] échecs consécutifs, le compte est verrouillé
/// [baseLock], puis le double à chaque nouvel échec (plafonné à [maxLock]).
/// Un PIN correct remet le compteur à zéro.
@immutable
class PinLockout {
  const PinLockout({this.failures = 0, this.lockedUntil});

  factory PinLockout.fromJson(String json) {
    final map = jsonDecode(json) as Map<String, Object?>;
    final until = map['lockedUntil'] as String?;
    return PinLockout(
      failures: map['failures']! as int,
      lockedUntil: until == null ? null : DateTime.parse(until),
    );
  }

  static const maxAttempts = 5;
  static const baseLock = Duration(minutes: 1);
  static const maxLock = Duration(hours: 1);

  final int failures;
  final DateTime? lockedUntil;

  bool isLocked(DateTime now) =>
      lockedUntil != null && now.isBefore(lockedUntil!);

  /// Essais restants avant le prochain verrouillage.
  int get remainingAttempts =>
      failures >= maxAttempts ? 0 : maxAttempts - failures;

  PinLockout registerFailure(DateTime now) {
    final count = failures + 1;
    if (count < maxAttempts) return PinLockout(failures: count);
    final factor = 1 << (count - maxAttempts).clamp(0, 10);
    var lock = baseLock * factor;
    if (lock > maxLock) lock = maxLock;
    return PinLockout(failures: count, lockedUntil: now.add(lock));
  }

  String toJson() => jsonEncode({
    'failures': failures,
    'lockedUntil': lockedUntil?.toUtc().toIso8601String(),
  });
}
