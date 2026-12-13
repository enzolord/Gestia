import 'dart:async';
import 'dart:convert';

import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/sync_applier.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/time/clock.dart';

/// Fin d'une session avec la caisse serveur.
class ClientSessionResult {
  const ClientSessionResult({this.welcome, this.rejection});

  /// `null` si la caisse n'a jamais accepté l'appareil.
  final WelcomeMessage? welcome;

  /// Refus explicite de la caisse (code réseau, version...).
  final RejectMessage? rejection;
}

/// Moteur d'un appareil connecté (caisse secondaire, tablette de salle,
/// écran cuisine) : pousse son journal local, applique celui de la caisse
/// serveur et mémorise où il en est pour reprendre après une coupure.
class SyncClientEngine {
  SyncClientEngine({
    required AppDatabase db,
    required Clock clock,
    required this.deviceId,
    required this.networkKey,
    this.appVersion = '',
    this.batchSize = 200,
    this.onWelcome,
    this.onSynced,
    this.onRejectedChange,
  }) : _db = db,
       _clock = clock,
       _outbox = OutboxRecorder(db, clock),
       _applier = SyncApplier(db, clock, authority: false);

  /// Réglage local : `<id caisse serveur>:<dernier seq reçu>`.
  static const cursorKey = 'sync_server_cursor';

  final AppDatabase _db;
  final Clock _clock;
  final OutboxRecorder _outbox;
  final SyncApplier _applier;
  final String deviceId;
  final String networkKey;
  final String appVersion;
  final int batchSize;
  final void Function(WelcomeMessage welcome)? onWelcome;
  final void Function(DateTime at)? onSynced;
  final void Function(String reason)? onRejectedChange;

  /// Échange avec la caisse jusqu'à la fermeture de [connection].
  Future<ClientSessionResult> run(SyncConnection connection) async {
    final (serverId, cursor) = await _readCursor();
    WelcomeMessage? welcome;
    RejectMessage? rejection;
    var inFlight = false;
    var queue = Future<void>.value();
    StreamSubscription<int>? pendingWatch;

    Future<void> push() async {
      if (welcome == null || inFlight) return;
      final entries = await _outbox.pending(limit: batchSize);
      if (entries.isEmpty) return;
      inFlight = true;
      connection.send(
        ChangeBatchMessage(
          changes: [
            for (final e in entries)
              SyncChange(
                seq: e.seq,
                table: e.entityTable,
                entityId: e.entityId,
                operation: e.operation.name,
                data: _decode(e.payload),
              ),
          ],
        ),
      );
    }

    Future<void> onMessage(SyncMessage message) async {
      switch (message) {
        case WelcomeMessage():
          if (serverId != null && serverId != message.serverDeviceId) {
            // Autre caisse serveur : son journal repart de zéro.
            await _writeCursor(message.serverDeviceId, 0);
            await connection.close();
            return;
          }
          welcome = message;
          onWelcome?.call(message);
          pendingWatch = _outbox.watchPendingCount().listen(
            (_) => queue = queue.then((_) => push()),
          );
        case RejectMessage():
          rejection = message;
          await connection.close();
        case ChangeBatchMessage() when welcome != null:
          var maxSeq = 0;
          for (final change in message.changes) {
            await _applier.apply(
              change,
              originDeviceId: welcome!.serverDeviceId,
            );
            if (change.seq > maxSeq) maxSeq = change.seq;
          }
          await _applier.retryParked();
          if (maxSeq > 0) {
            await _writeCursor(welcome!.serverDeviceId, maxSeq);
          }
          connection.send(
            AckMessage(seqs: [for (final c in message.changes) c.seq]),
          );
          onSynced?.call(_clock.now());
        case AckMessage() when welcome != null:
          await _outbox.markSynced(message.seqs);
          message.rejected.values.forEach(onRejectedChange?.call ?? (_) {});
          inFlight = false;
          onSynced?.call(_clock.now());
          await push();
        case _:
          break;
      }
    }

    final sub = connection.messages.listen(
      (m) => queue = queue.then((_) => onMessage(m)),
    );
    connection.send(
      HelloMessage(
        deviceId: deviceId,
        schemaVersion: _db.schemaVersion,
        appVersion: appVersion,
        networkKey: networkKey,
        cursor: cursor,
      ),
    );
    await connection.done;
    await sub.cancel();
    await queue;
    await pendingWatch?.cancel();
    return ClientSessionResult(welcome: welcome, rejection: rejection);
  }

  Future<(String?, int)> _readCursor() async {
    final row = await (_db.select(
      _db.localSettings,
    )..where((s) => s.key.equals(cursorKey))).getSingleOrNull();
    if (row == null) return (null, 0);
    final i = row.value.lastIndexOf(':');
    return (row.value.substring(0, i), int.parse(row.value.substring(i + 1)));
  }

  Future<void> _writeCursor(String serverId, int seq) => _db
      .into(_db.localSettings)
      .insertOnConflictUpdate(
        LocalSettingsCompanion.insert(key: cursorKey, value: '$serverId:$seq'),
      );

  static Map<String, Object?> _decode(String payload) =>
      jsonDecode(payload) as Map<String, Object?>;
}
