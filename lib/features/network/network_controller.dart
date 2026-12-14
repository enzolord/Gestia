import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/sync_client_engine.dart';
import 'package:gestia/core/sync/sync_server_engine.dart';
import 'package:gestia/core/sync/transport/local_transport.dart';

/// Version de l'application annoncée aux autres appareils.
const gestiaAppVersion = '1.0.0+1';

/// Rôle de l'appareil sur le réseau local du restaurant.
enum NetworkRole {
  /// Hors ligne : ventes gardées en local.
  off,

  /// PC de la caisse principale : héberge le serveur.
  server,

  /// Caisse secondaire, tablette de salle, écran cuisine.
  client,
}

class NetworkConfig {
  const NetworkConfig({
    this.role = NetworkRole.off,
    this.networkKey = '',
    this.manualAddress = '',
  });

  /// Longueur minimale du code réseau.
  static const minKeyLength = 4;

  final NetworkRole role;

  /// Code partagé par tous les appareils du restaurant.
  final String networkKey;

  /// Adresse `ip` ou `ip:port` de la caisse, si la découverte automatique
  /// est bloquée par le routeur.
  final String manualAddress;

  /// `(hôte, port)` saisis à la main, ou `null`.
  (String, int)? get manualTarget => manualTargetFor(GestiaService.defaultPort);

  /// Comme [manualTarget], avec le port par défaut du produit Gestia.
  (String, int)? manualTargetFor(int defaultPort) {
    final value = manualAddress.trim();
    if (value.isEmpty) return null;
    final i = value.lastIndexOf(':');
    if (i <= 0) return (value, defaultPort);
    final port = int.tryParse(value.substring(i + 1));
    return port == null ? null : (value.substring(0, i), port);
  }
}

enum NetworkPhase {
  off,
  unsupported,
  starting,
  serving,
  searching,
  connecting,
  connected,
  rejected,
  error,
}

class NetworkState {
  const NetworkState({
    this.config = const NetworkConfig(),
    this.phase = NetworkPhase.off,
    this.message,
    this.peers = const [],
    this.serverAddress,
    this.lastSyncAt,
  });

  final NetworkConfig config;
  final NetworkPhase phase;
  final String? message;

  /// Appareils connectés (caisse serveur).
  final List<ConnectedPeer> peers;

  /// Caisse à laquelle cet appareil est relié (client).
  final String? serverAddress;
  final DateTime? lastSyncAt;

  NetworkState copyWith({
    NetworkConfig? config,
    NetworkPhase? phase,
    String? message,
    List<ConnectedPeer>? peers,
    String? serverAddress,
    DateTime? lastSyncAt,
  }) => NetworkState(
    config: config ?? this.config,
    phase: phase ?? this.phase,
    message: message,
    peers: peers ?? this.peers,
    serverAddress: serverAddress ?? this.serverAddress,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
  );
}

final localTransportProvider = Provider<LocalTransport>(
  (ref) => createLocalTransport(
    discoveryPort: ref.watch(editionProvider).discoveryPort,
  ),
);

final networkControllerProvider =
    NotifierProvider<NetworkController, NetworkState>(NetworkController.new);

/// Démarre et surveille la synchro locale selon le rôle de l'appareil.
///
/// Configuration gardée dans `local_settings` (jamais synchronisée) ; au
/// lancement, le rôle enregistré redémarre automatiquement.
class NetworkController extends Notifier<NetworkState> {
  static const roleKey = 'network_role';
  static const keyKey = 'network_key';
  static const addressKey = 'network_manual_address';

  /// Incrémenté à chaque arrêt : les boucles d'un ancien démarrage
  /// s'arrêtent d'elles-mêmes.
  int _generation = 0;
  final _cleanups = <Future<void> Function()>[];

  @override
  NetworkState build() {
    ref.onDispose(_stop);
    unawaited(_loadAndStart());
    return const NetworkState();
  }

  AppDatabase get _db => ref.read(databaseProvider);

  /// Enregistre la configuration et (re)démarre le réseau.
  Future<void> configure(NetworkConfig config) async {
    await _db.transaction(() async {
      for (final (key, value) in [
        (roleKey, config.role.name),
        (keyKey, config.networkKey),
        (addressKey, config.manualAddress),
      ]) {
        await _db
            .into(_db.localSettings)
            .insertOnConflictUpdate(
              LocalSettingsCompanion.insert(key: key, value: value),
            );
      }
    });
    await _start(config);
  }

  Future<void> _loadAndStart() async {
    final rows = await _db.select(_db.localSettings).get();
    final settings = {for (final r in rows) r.key: r.value};
    final config = NetworkConfig(
      role:
          NetworkRole.values.asNameMap()[settings[roleKey]] ?? NetworkRole.off,
      networkKey: settings[keyKey] ?? '',
      manualAddress: settings[addressKey] ?? '',
    );
    if (!ref.mounted) return;
    await _start(config);
  }

  Future<void> _start(NetworkConfig config) async {
    await _stop();
    final generation = _generation;
    final transport = ref.read(localTransportProvider);
    if (config.role == NetworkRole.off) {
      state = NetworkState(config: config);
      return;
    }
    if (!transport.isSupported) {
      state = NetworkState(
        config: config,
        phase: NetworkPhase.unsupported,
        message: 'Le réseau local n’est pas disponible sur cette plateforme.',
      );
      return;
    }
    state = NetworkState(config: config, phase: NetworkPhase.starting);
    final deviceId = await ref.read(deviceIdProvider.future);
    if (generation != _generation) return;
    if (config.role == NetworkRole.server) {
      await _startServer(transport, config, deviceId);
    } else {
      unawaited(_clientLoop(transport, config, deviceId, generation));
    }
  }

  Future<void> _startServer(
    LocalTransport transport,
    NetworkConfig config,
    String deviceId,
  ) async {
    final server = transport.createServer();
    final discovery = transport.createDiscovery();
    final engine = SyncServerEngine(
      db: _db,
      clock: ref.read(clockProvider),
      deviceId: deviceId,
      networkKey: config.networkKey,
      appVersion: gestiaAppVersion,
    );
    try {
      final port = await server.start(port: ref.read(editionProvider).syncPort);
      final subscription = engine.serve(server.connections);
      final peers = engine.peers.listen(
        (p) => state = state.copyWith(peers: p, message: state.message),
      );
      _cleanups.add(() async {
        await peers.cancel();
        await subscription.cancel();
        await engine.stop();
        await discovery.stop();
        await server.stop();
      });
      await discovery.advertise(
        GestiaService(deviceId: deviceId, host: '', port: port),
      );
      state = state.copyWith(
        phase: NetworkPhase.serving,
        message: 'Caisse serveur à l’écoute (port $port).',
      );
    } on Object catch (e) {
      await server.stop();
      state = state.copyWith(
        phase: NetworkPhase.error,
        message: 'Impossible de démarrer le serveur : $e',
      );
    }
  }

  Future<void> _clientLoop(
    LocalTransport transport,
    NetworkConfig config,
    String deviceId,
    int generation,
  ) async {
    final client = transport.createClient();
    var delay = const Duration(seconds: 2);
    bool alive() => generation == _generation && ref.mounted;

    while (alive()) {
      final target = await _findServer(transport, config, alive);
      if (!alive()) return;
      if (target != null) {
        final (host, port) = target;
        state = state.copyWith(
          phase: NetworkPhase.connecting,
          serverAddress: '$host:$port',
        );
        try {
          final connection = await client.connect(host, port);
          _cleanups.add(connection.close);
          final engine = SyncClientEngine(
            db: _db,
            clock: ref.read(clockProvider),
            deviceId: deviceId,
            networkKey: config.networkKey,
            appVersion: gestiaAppVersion,
            onWelcome: (_) {
              delay = const Duration(seconds: 2);
              if (alive()) {
                state = state.copyWith(phase: NetworkPhase.connected);
              }
            },
            onSynced: (at) {
              if (alive()) state = state.copyWith(lastSyncAt: at);
            },
            onRejectedChange: (reason) {
              if (alive()) state = state.copyWith(message: reason);
            },
          );
          final result = await engine.run(connection);
          _cleanups.remove(connection.close);
          if (!alive()) return;
          if (result.rejection != null) {
            state = state.copyWith(
              phase: NetworkPhase.rejected,
              message: result.rejection!.reason,
            );
            return;
          }
        } on Object {
          // Caisse injoignable : nouvel essai après une pause.
        }
      }
      if (!alive()) return;
      state = state.copyWith(
        phase: NetworkPhase.searching,
        message: 'Recherche de la caisse serveur…',
      );
      await Future<void>.delayed(delay);
      delay = Duration(seconds: min(delay.inSeconds * 2, 30));
    }
  }

  Future<(String, int)?> _findServer(
    LocalTransport transport,
    NetworkConfig config,
    bool Function() alive,
  ) async {
    final manual = config.manualTargetFor(ref.read(editionProvider).syncPort);
    if (manual != null) return manual;
    state = state.copyWith(
      phase: NetworkPhase.searching,
      message: 'Recherche de la caisse serveur…',
    );
    final discovery = transport.createDiscovery();
    Future<void> stop() => discovery.stop();
    _cleanups.add(stop);
    try {
      final service = await discovery.discover().first.timeout(
        const Duration(seconds: 8),
      );
      return (service.host, service.port);
    } on Object {
      return null;
    } finally {
      _cleanups.remove(stop);
      await discovery.stop();
    }
  }

  Future<void> _stop() async {
    _generation++;
    final cleanups = _cleanups.reversed.toList();
    _cleanups.clear();
    for (final cleanup in cleanups) {
      try {
        await cleanup();
      } on Object {
        // Arrêt au mieux : une ressource déjà fermée n'empêche pas la suite.
      }
    }
  }
}
