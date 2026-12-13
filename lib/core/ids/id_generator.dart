import 'package:uuid/uuid.dart';

/// Génère les identifiants des entités directement sur l'appareil.
///
/// On utilise des UUID v7 : uniques sans coordination (indispensable hors
/// ligne, plusieurs appareils créent des commandes en parallèle) et triés
/// dans le temps, ce qui garde les index SQLite compacts.
abstract interface class IdGenerator {
  String newId();
}

/// Implémentation par défaut basée sur UUID v7.
class UuidV7Generator implements IdGenerator {
  const UuidV7Generator();

  static const _uuid = Uuid();

  @override
  String newId() => _uuid.v7();
}
