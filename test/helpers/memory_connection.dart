import 'dart:async';

import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/sync_message.dart';

/// Connexion en mémoire entre deux moteurs de synchro. Chaque message passe
/// par l'encodage JSON, comme sur le réseau.
class MemoryConnection implements SyncConnection {
  MemoryConnection._(this.peerAddress, this._done);

  static (MemoryConnection, MemoryConnection) pair() {
    final done = Completer<void>();
    final a = MemoryConnection._('client', done);
    final b = MemoryConnection._('server', done);
    a._other = b;
    b._other = a;
    return (a, b);
  }

  late final MemoryConnection _other;

  /// L'autre extrémité.
  MemoryConnection get other => _other;
  final Completer<void> _done;
  final _inbox = StreamController<SyncMessage>.broadcast();

  /// Messages envoyés par ce côté, pour les vérifications.
  final sent = <SyncMessage>[];

  @override
  final String peerAddress;

  @override
  Stream<SyncMessage> get messages => _inbox.stream;

  @override
  void send(SyncMessage message) {
    if (_done.isCompleted) return;
    sent.add(message);
    _other._inbox.add(SyncMessage.decode(message.encode()));
  }

  @override
  Future<void> close() async {
    if (_done.isCompleted) return;
    _done.complete();
    await Future.wait([_inbox.close(), _other._inbox.close()]);
  }

  @override
  Future<void> get done => _done.future;
}

/// Attend que [condition] devienne vraie (traitements asynchrones).
Future<void> eventually(
  FutureOr<bool> Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition jamais remplie');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
