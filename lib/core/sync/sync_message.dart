import 'dart:convert';

/// Messages échangés sur le réseau local (WebSocket) entre la caisse
/// serveur et les autres appareils. Format JSON.
///
/// Deux niveaux de version :
/// - l'**enveloppe** (`v`) est figée ; une enveloppe inconnue lève une
///   [FormatException] ;
/// - le **protocole** est négocié dans [HelloMessage] / [WelcomeMessage] :
///   chaque appareil annonce l'intervalle qu'il comprend et le serveur
///   retient la plus haute version commune.
///
/// Compatibilité entre versions de l'application : un type de message
/// inconnu devient [UnknownMessage] (ignoré), un champ inconnu est ignoré,
/// un champ absent prend sa valeur par défaut.
///
/// Flux :
/// 1. le client envoie [HelloMessage] (avec son curseur de rattrapage) ;
/// 2. le serveur répond [WelcomeMessage] ou [RejectMessage] ;
/// 3. chaque côté pousse ses modifications en [ChangeBatchMessage] ;
/// 4. le destinataire répond [AckMessage] avec les `seq` traités.
sealed class SyncMessage {
  const SyncMessage();

  /// Version de l'enveloppe JSON (ne change pas avec le protocole).
  static const envelopeVersion = 1;

  String get type;

  Map<String, Object?> payloadToJson();

  String encode() => jsonEncode({
    'v': envelopeVersion,
    'type': type,
    'payload': payloadToJson(),
  });

  static SyncMessage decode(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map<String, Object?>) {
      throw const FormatException('Message réseau mal formé');
    }
    final version = json['v'];
    if (version != envelopeVersion) {
      throw FormatException('Version d’enveloppe non supportée : $version');
    }
    final payload = json['payload'];
    if (payload is! Map<String, Object?>) {
      throw const FormatException('Message réseau sans contenu');
    }
    return switch (json['type']) {
      HelloMessage.typeName => HelloMessage.fromJson(payload),
      WelcomeMessage.typeName => WelcomeMessage.fromJson(payload),
      RejectMessage.typeName => RejectMessage.fromJson(payload),
      ChangeBatchMessage.typeName => ChangeBatchMessage(
        changes: (payload['changes']! as List<Object?>)
            .cast<Map<String, Object?>>()
            .map(SyncChange.fromJson)
            .toList(),
      ),
      AckMessage.typeName => AckMessage.fromJson(payload),
      final String other => UnknownMessage(other),
      _ => throw const FormatException('Type de message absent'),
    };
  }
}

/// Versions du protocole de synchronisation comprises par cette application.
abstract final class SyncProtocol {
  /// Version la plus récente parlée par cette application.
  static const current = 2;

  /// Plus ancienne version encore acceptée.
  static const minSupported = 2;

  /// Plus haute version commune aux deux intervalles, ou `null`.
  static int? negotiate({required int peerMin, required int peerMax}) {
    final best = peerMax < current ? peerMax : current;
    final floor = peerMin > minSupported ? peerMin : minSupported;
    return best >= floor ? best : null;
  }
}

/// Présentation d'un appareil à la connexion.
class HelloMessage extends SyncMessage {
  const HelloMessage({
    required this.deviceId,
    required this.schemaVersion,
    this.minProtocol = SyncProtocol.minSupported,
    this.maxProtocol = SyncProtocol.current,
    this.appVersion = '',
    this.networkKey = '',
    this.cursor = 0,
  });

  /// Un appareil d'une version sans négociation annonce le protocole 1.
  factory HelloMessage.fromJson(Map<String, Object?> json) => HelloMessage(
    deviceId: json['deviceId']! as String,
    schemaVersion: json['schemaVersion']! as int,
    minProtocol: json['minProtocol'] as int? ?? 1,
    maxProtocol: json['maxProtocol'] as int? ?? 1,
    appVersion: json['appVersion'] as String? ?? '',
    networkKey: json['networkKey'] as String? ?? '',
    cursor: json['cursor'] as int? ?? 0,
  );

  static const typeName = 'hello';

  final String deviceId;

  /// Version du schéma local : informative, des schémas différents peuvent
  /// synchroniser (champs et tables inconnus sont tolérés).
  final int schemaVersion;
  final int minProtocol;
  final int maxProtocol;
  final String appVersion;

  /// Code du réseau du restaurant : sans lui, le serveur refuse l'appareil.
  final String networkKey;

  /// Dernier `seq` du journal serveur déjà reçu (rattrapage).
  final int cursor;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {
    'deviceId': deviceId,
    'schemaVersion': schemaVersion,
    'minProtocol': minProtocol,
    'maxProtocol': maxProtocol,
    'appVersion': appVersion,
    'networkKey': networkKey,
    'cursor': cursor,
  };
}

/// Réponse du serveur à un [HelloMessage] accepté.
class WelcomeMessage extends SyncMessage {
  const WelcomeMessage({
    required this.serverDeviceId,
    required this.protocol,
    required this.schemaVersion,
    this.appVersion = '',
  });

  factory WelcomeMessage.fromJson(Map<String, Object?> json) => WelcomeMessage(
    serverDeviceId: json['serverDeviceId']! as String,
    protocol: json['protocol']! as int,
    schemaVersion: json['schemaVersion'] as int? ?? 0,
    appVersion: json['appVersion'] as String? ?? '',
  );

  static const typeName = 'welcome';

  final String serverDeviceId;

  /// Version de protocole retenue pour la session.
  final int protocol;
  final int schemaVersion;
  final String appVersion;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {
    'serverDeviceId': serverDeviceId,
    'protocol': protocol,
    'schemaVersion': schemaVersion,
    'appVersion': appVersion,
  };
}

/// Raisons de refus d'un appareil.
enum RejectCode { badNetworkKey, protocolMismatch, invalidHello, unknown }

/// Refus de connexion, suivi de la fermeture.
class RejectMessage extends SyncMessage {
  const RejectMessage({required this.code, required this.reason});

  factory RejectMessage.fromJson(Map<String, Object?> json) => RejectMessage(
    code: RejectCode.values.asNameMap()[json['code']] ?? RejectCode.unknown,
    reason: json['reason'] as String? ?? '',
  );

  static const typeName = 'reject';

  final RejectCode code;
  final String reason;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {'code': code.name, 'reason': reason};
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

/// Accusé de réception d'un lot. Les `seq` refusés par le serveur (règles
/// anti-fraude, données invalides) sont aussi accusés, pour ne pas être
/// renvoyés en boucle, et listés dans [rejected].
class AckMessage extends SyncMessage {
  const AckMessage({required this.seqs, this.rejected = const {}});

  factory AckMessage.fromJson(Map<String, Object?> json) => AckMessage(
    seqs: (json['seqs']! as List<Object?>).cast<int>(),
    rejected: {
      for (final r
          in (json['rejected'] as List<Object?>? ?? const [])
              .cast<Map<String, Object?>>())
        r['seq']! as int: r['reason'] as String? ?? '',
    },
  );

  static const typeName = 'ack';

  final List<int> seqs;
  final Map<int, String> rejected;

  @override
  String get type => typeName;

  @override
  Map<String, Object?> payloadToJson() => {
    'seqs': seqs,
    if (rejected.isNotEmpty)
      'rejected': [
        for (final e in rejected.entries) {'seq': e.key, 'reason': e.value},
      ],
  };
}

/// Message d'une version plus récente de l'application : ignoré.
class UnknownMessage extends SyncMessage {
  const UnknownMessage(this.type);

  @override
  final String type;

  @override
  Map<String, Object?> payloadToJson() => const {};
}

/// Une entrée du journal de synchronisation, telle que transmise.
///
/// `seq` est le numéro dans le journal de l'émetteur ; `0` pour une
/// correction envoyée par le serveur hors journal.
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
