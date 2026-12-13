import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// Contenu d'une entrée du journal d'audit, tel qu'il est scellé.
///
/// L'empreinte couvre tous les champs et l'empreinte de l'entrée
/// précédente du même appareil : modifier, supprimer ou insérer une entrée
/// casse la chaîne à partir de ce point.
@immutable
class AuditRecord {
  const AuditRecord({
    required this.deviceId,
    required this.sequence,
    required this.action,
    required this.createdAt,
    required this.previousHash,
    this.entityTable,
    this.entityId,
    this.staffId,
    this.amountXaf,
    this.reason,
    this.details = const {},
  });

  final String deviceId;
  final int sequence;
  final String action;
  final DateTime createdAt;
  final String previousHash;
  final String? entityTable;
  final String? entityId;
  final String? staffId;
  final int? amountXaf;
  final String? reason;
  final Map<String, Object?> details;

  /// Représentation canonique (clés triées, dates UTC ISO-8601).
  String canonical() => jsonEncode(
    _sorted({
      'action': action,
      'amountXaf': amountXaf,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'details': details,
      'deviceId': deviceId,
      'entityId': entityId,
      'entityTable': entityTable,
      'previousHash': previousHash,
      'reason': reason,
      'sequence': sequence,
      'staffId': staffId,
    }),
  );

  /// Empreinte SHA-256 (hexadécimal) de [canonical].
  String computeHash() => sha256Hex(canonical());
}

/// Empreinte de départ d'une chaîne (aucune entrée précédente).
const genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

String sha256Hex(String content) =>
    sha256.convert(utf8.encode(content)).toString();

/// JSON aux clés triées à tous les niveaux, pour une empreinte stable.
Object? _sorted(Object? value) => switch (value) {
  final Map<dynamic, dynamic> map => {
    for (final key in map.keys.map((k) => '$k').toList()..sort())
      key: _sorted(map[key]),
  },
  final List<dynamic> list => [for (final v in list) _sorted(v)],
  _ => value,
};

/// Encodage canonique réutilisable (factures, rapports).
String canonicalJson(Object? value) => jsonEncode(_sorted(value));

/// Entrée stockée : contenu scellé et empreinte enregistrée.
@immutable
class SealedAuditRecord {
  const SealedAuditRecord(this.record, this.hash);

  final AuditRecord record;
  final String hash;
}

/// Rupture détectée dans la chaîne d'un appareil.
@immutable
class AuditBreak {
  const AuditBreak({
    required this.deviceId,
    required this.sequence,
    required this.reason,
  });

  final String deviceId;
  final int sequence;
  final String reason;

  @override
  String toString() => '$deviceId #$sequence : $reason';
}

/// Résultat de la vérification du journal.
@immutable
class AuditVerification {
  const AuditVerification({required this.entryCount, required this.breaks});

  final int entryCount;
  final List<AuditBreak> breaks;

  bool get isIntact => breaks.isEmpty;
}

/// Vérifie les chaînes d'empreintes, une par appareil.
abstract final class AuditChainVerifier {
  static AuditVerification verify(Iterable<SealedAuditRecord> entries) {
    final byDevice = <String, List<SealedAuditRecord>>{};
    for (final e in entries) {
      byDevice.putIfAbsent(e.record.deviceId, () => []).add(e);
    }
    final breaks = <AuditBreak>[];
    var count = 0;
    for (final MapEntry(key: device, value: chain) in byDevice.entries) {
      chain.sort((a, b) => a.record.sequence.compareTo(b.record.sequence));
      var expectedPrevious = genesisHash;
      var expectedSequence = 1;
      for (final entry in chain) {
        count++;
        final r = entry.record;
        if (r.sequence != expectedSequence) {
          breaks.add(
            AuditBreak(
              deviceId: device,
              sequence: r.sequence,
              reason: 'entrée manquante avant celle-ci',
            ),
          );
        } else if (r.previousHash != expectedPrevious) {
          breaks.add(
            AuditBreak(
              deviceId: device,
              sequence: r.sequence,
              reason: 'chaînage rompu',
            ),
          );
        } else if (r.computeHash() != entry.hash) {
          breaks.add(
            AuditBreak(
              deviceId: device,
              sequence: r.sequence,
              reason: 'contenu modifié',
            ),
          );
        }
        expectedPrevious = entry.hash;
        expectedSequence = r.sequence + 1;
      }
    }
    return AuditVerification(entryCount: count, breaks: breaks);
  }
}
