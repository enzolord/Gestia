import 'dart:convert';

/// Messages échangés sur le réseau local (WebSocket) entre la caisse
/// serveur et les autres appareils. Format JSON versionné.
///
/// Flux V1 :
/// 1. le client envoie [HelloMessage] ;
/// 2. chaque appareil pousse ses modifications en [ChangeBatchMessage] ;
/// 3. le destinataire répond [AckMessage] avec les `seq` appliqués, que
///    l'émetteur marque comme synchronisés dans son journal.
sealed class SyncMessage {
  const SyncMessage();

  static const protocolVersion = 1;

  String get type;

  Map<String, Object?> payloadToJson();

  String encode() => jsonEncode({
    'v': protocolVersion,
    'type': type,
    'payload': payloadToJson(),
  });

  static SyncMessage decode(String raw) {
    final json = jsonDecode(raw) as Map<String, Object?>;
    final version = json['v'];
    if (version != protocolVersion) {
      throw FormatException('Version de protocole non supportée : $version');
    }
    final payload = json['payload']! as Map<String, Object?>;
    return switch (json['type']) {
      HelloMessage.typeName => HelloMessage(
        deviceId: payload['deviceId']! as String,
        schemaVersion: payload['schemaVersion']! as int,
      ),
      ChangeBatchMessage.typeName => ChangeBatchMessage(
        changes: (payload['changes']! as List<Object?>)
            .cast<Map<String, Object?>>()
            .map(SyncChange.fromJson)
            .toList(),
      ),
      AckMessage.typeName => AckMessage(
        seqs: (payload['seqs']! as List<Object?>).cast<int>(),
      ),
      final other => throw FormatException('Type de message inconnu : $other'),
    };
  }
}

class HelloMessage extends SyncMessage {
  const HelloMessage({required this.deviceId, required this.schemaVersion});

  static const typeName = 'hello';

  final String deviceId;

  /// Deux appareils ne synchronisent que s'ils ont le même schéma.
  final int schemaVersion;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {
    'deviceId': deviceId,
    'schemaVersion': schemaVersion,
  };
}

class ChangeBatchMessage extends SyncMessage {
  const ChangeBatchMessage({required this.changes});

  static const typeName = 'changes';

  final List<SyncChange> changes;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {
    'changes': [for (final c in changes) c.toJson()],
  };
}

class AckMessage extends SyncMessage {
  const AckMessage({required this.seqs});

  static const typeName = 'ack';

  final List<int> seqs;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {'seqs': seqs};
}

/// Une entrée du journal de synchronisation, telle que transmise.
class SyncChange {
  const SyncChange({
    required this.seq,
    required this.table,
    required this.entityId,
    required this.operation,
    required this.data,
  });

  factory SyncChange.fromJson(Map<String, Object?> json) => SyncChange(
    seq: json['seq']! as int,
    table: json['table']! as String,
    entityId: json['entityId']! as String,
    operation: json['op']! as String,
    data: json['data']! as Map<String, Object?>,
  );

  final int seq;
  final String table;
  final String entityId;
  final String operation;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'seq': seq,
    'table': table,
    'entityId': entityId,
    'op': operation,
    'data': data,
  };
}
