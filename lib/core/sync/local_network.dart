import 'package:gestia/core/sync/sync_message.dart';

/// Contrats de la communication sur le réseau local, sans internet.
///
/// Les moteurs de synchronisation ne dépendent que de ces interfaces :
/// l'implémentation WebSocket + annonce UDP vit dans `transport/`, et les
/// tests utilisent des connexions en mémoire.

/// Service annoncé par la caisse serveur.
class GestiaService {
  const GestiaService({
    required this.deviceId,
    required this.host,
    required this.port,
  });

  /// Port TCP par défaut du serveur de caisse.
  static const defaultPort = 47600;

  final String deviceId;
  final String host;
  final int port;

  @override
  String toString() => '$host:$port';
}

/// Connexion établie entre deux appareils (un client et la caisse serveur).
abstract interface class SyncConnection {
  /// Adresse de l'autre appareil, pour l'affichage.
  String get peerAddress;

  /// Messages reçus ; les messages illisibles sont écartés.
  Stream<SyncMessage> get messages;

  void send(SyncMessage message);

  Future<void> close();

  /// Se termine quand la connexion est fermée, d'un côté ou de l'autre.
  Future<void> get done;
}

/// Annonce et découverte de la caisse serveur sur le Wi-Fi local.
abstract interface class LocalServiceDiscovery {
  Future<void> advertise(GestiaService service);
  Stream<GestiaService> discover();
  Future<void> stop();
}

/// Serveur hébergé par le PC de caisse.
abstract interface class LocalSyncServer {
  /// Démarre l'écoute et renvoie le port effectif (`0` : port libre).
  Future<int> start({int port = GestiaService.defaultPort});
  Stream<SyncConnection> get connections;
  Future<void> stop();
}

/// Connexion d'un appareil (caisse secondaire, tablette, cuisine) au serveur.
abstract interface class LocalSyncClient {
  Future<SyncConnection> connect(String host, int port);
}
