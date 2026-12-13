import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdateQuery;

import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';

/// Appareil connecté à la caisse serveur.
class ConnectedPeer {
  const ConnectedPeer({
    required this.deviceId,
    required this.address,
    required this.appVersion,
    required this.protocol,
  });

  final String deviceId;
  final String address;
  final String appVersion;
  final int protocol;
}

/// Moteur de la caisse principale : accepte les appareils, applique leurs
/// modifications (règles anti-fraude comprises) et relaie à tous le journal
/// commun (rattrapage à la connexion puis direct).
class SyncServerEngine {
  SyncServerEngine({
    required AppDatabase db,
    required Clock clock,
    required this.deviceId,
    required this.networkKey,
    this.appVersion = '',
    this.helloTimeout = const Duration(seconds: 10),
    this.batchSize = 200,
  }) : _db = db,
       _outbox = OutboxRecorder(db, clock),
       _applier = SyncApplier(db, clock, authority: true);

  final AppDatabase _db;
  final OutboxRecorder _outbox;
  final SyncApplier _applier;
  final String deviceId;
  final String networkKey;
  final String appVersion;
  final Duration helloTimeout;
  final int batchSize;

  final _sessions = <_Session>{};
  final _peers = StreamController<List<ConnectedPeer>>.broadcast();
  StreamSubscription<void>? _journalWatch;

  /// Appareils connectés, mis à jour à chaque arrivée ou départ.
  Stream<List<ConnectedPeer>> get peers => _peers.stream;

  List<ConnectedPeer> get currentPeers => [
    for (final s in _sessions)
      if (s.peer != null) s.peer!,
  ];

  /// Branche le moteur sur les connexions entrantes du serveur.
  StreamSubscription<SyncConnection> serve(Stream<SyncConnection> incoming) {
    _journalWatch ??= _db
        .tableUpdates(TableUpdateQuery.onAllTables([_db.syncOutbox]))
        .listen((_) => _flushAll());
    return incoming.listen((c) => unawaited(handle(c)));
  }

  /// Gère une connexion jusqu'à sa fermeture.
  Future<void> handle(SyncConnection connection) async {
    final session = _Session(connection);
    _sessions.add(session);
    final sub = connection.messages.listen(
      (m) => session.queue = session.queue.then((_) => _onMessage(session, m)),
    );
    final timer = Timer(helloTimeout, () {
      if (session.peer == null) unawaited(connection.close());
    });
    await connection.done;
    timer.cancel();
    await sub.cancel();
    _sessions.remove(session);
    _emitPeers();
  }

  Future<void> stop() async {
    await _journalWatch?.cancel();
    _journalWatch = null;
    for (final s in _sessions.toList()) {
      await s.connection.close();
    }
    await _peers.close();
  }

  Future<void> _onMessage(_Session session, SyncMessage message) async {
    switch (message) {
      case HelloMessage():
        await _onHello(session, message);
      case ChangeBatchMessage() when session.peer != null:
        await _onChanges(session, message);
      case AckMessage() || UnknownMessage():
        // Accusés des appareils : le curseur côté appareil fait foi.
        break;
      case _:
        // Message avant présentation ou réservé au serveur : ignoré.
        break;
    }
  }

  Future<void> _onHello(_Session session, HelloMessage hello) async {
    if (session.peer != null) return;
    final protocol = SyncProtocol.negotiate(
      peerMin: hello.minProtocol,
      peerMax: hello.maxProtocol,
    );
    final reject = _validate(hello, protocol);
    if (reject != null) {
      session.connection.send(reject);
      await session.connection.close();
      return;
    }
    // Une seule session par appareil : la plus récente remplace l'ancienne.
    for (final other in _sessions.toList()) {
      if (other != session && other.peer?.deviceId == hello.deviceId) {
        await other.connection.close();
      }
    }
    session
      ..peer = ConnectedPeer(
        deviceId: hello.deviceId,
        address: session.connection.peerAddress,
        appVersion: hello.appVersion,
        protocol: protocol!,
      )
      ..sentUpTo = hello.cursor;
    session.connection.send(
      WelcomeMessage(
        serverDeviceId: deviceId,
        protocol: protocol,
        schemaVersion: _db.schemaVersion,
        appVersion: appVersion,
      ),
    );
    _emitPeers();
    await _flush(session);
  }

  Future<void> _onChanges(_Session session, ChangeBatchMessage batch) async {
    final origin = session.peer!.deviceId;
    final rejected = <int, String>{};
    final corrections = <SyncChange>[];
    for (final change in batch.changes) {
      final result = await _applier.apply(change, originDeviceId: origin);
      if (result.status == ApplyStatus.rejected) {
        rejected[change.seq] = result.reason ?? '';
      }
      final correction = result.correction;
      if (correction != null) {
        corrections.add(
          SyncChange(
            seq: 0,
            table: change.table,
            entityId: change.entityId,
            operation: 'upsert',
            data: correction,
          ),
        );
      }
    }
    await _applier.retryParked();
    session.connection.send(
      AckMessage(
        seqs: [for (final c in batch.changes) c.seq],
        rejected: rejected,
      ),
    );
    if (corrections.isNotEmpty) {
      session.connection.send(ChangeBatchMessage(changes: corrections));
    }
  }

  RejectMessage? _validate(HelloMessage hello, int? protocol) {
    if (hello.deviceId.isEmpty || hello.deviceId == deviceId) {
      return const RejectMessage(
        code: RejectCode.invalidHello,
        reason: 'Identifiant d’appareil invalide.',
      );
    }
    if (!_sameKey(hello.networkKey, networkKey)) {
      return const RejectMessage(
        code: RejectCode.badNetworkKey,
        reason: 'Code réseau incorrect.',
      );
    }
    if (protocol == null) {
      return RejectMessage(
        code: RejectCode.protocolMismatch,
        reason:
            'Versions incompatibles (appareil ${hello.minProtocol}-'
            '${hello.maxProtocol}, caisse ${SyncProtocol.minSupported}-'
            '${SyncProtocol.current}) : mettez à jour l’application.',
      );
    }
    return null;
  }

  void _flushAll() {
    for (final s in _sessions) {
      if (s.peer != null) unawaited(_flush(s));
    }
  }

  /// Envoie à [session] tout le journal qu'elle n'a pas encore reçu, sauf
  /// ses propres modifications.
  Future<void> _flush(_Session session) async {
    if (session.flushing) {
      session.flushAgain = true;
      return;
    }
    session.flushing = true;
    try {
      do {
        session.flushAgain = false;
        while (true) {
          final entries = await _outbox.entriesAfter(
            session.sentUpTo,
            limit: batchSize,
          );
          if (entries.isEmpty) break;
          final own = session.peer!.deviceId;
          final changes = [
            for (final e in entries)
              if (e.originDeviceId != own)
                SyncChange(
                  seq: e.seq,
                  table: e.entityTable,
                  entityId: e.entityId,
                  operation: e.operation.name,
                  data: jsonDecode(e.payload) as Map<String, Object?>,
                ),
          ];
          if (changes.isNotEmpty) {
            session.connection.send(ChangeBatchMessage(changes: changes));
          }
          session.sentUpTo = entries.last.seq;
        }
      } while (session.flushAgain);
    } finally {
      session.flushing = false;
    }
  }

  void _emitPeers() {
    if (!_peers.isClosed) _peers.add(currentPeers);
  }

  /// Comparaison en temps constant du code réseau.
  static bool _sameKey(String a, String b) {
    final x = utf8.encode(a);
    final y = utf8.encode(b);
    var diff = x.length ^ y.length;
    for (var i = 0; i < x.length && i < y.length; i++) {
      diff |= x[i] ^ y[i];
    }
    return diff == 0;
  }
}

class _Session {
  _Session(this.connection);

  final SyncConnection connection;
  ConnectedPeer? peer;
  int sentUpTo = 0;
  bool flushing = false;
  bool flushAgain = false;

  /// Traitement séquentiel des messages d'un même appareil.
  Future<void> queue = Future.value();
}
