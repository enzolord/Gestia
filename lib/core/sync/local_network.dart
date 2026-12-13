import 'package:gestia/core/sync/sync_message.dart';

/// Contrats de la communication sur le réseau local, sans internet.
///
/// Implémentations prévues (prochaine étape) : annonce et découverte mDNS
/// (service `_gestia._tcp`) et serveur WebSocket hébergé par la caisse
/// principale. Les interfaces sont posées dès maintenant pour que les
/// modules métier ne dépendent jamais du transport.

/// Service annoncé par la caisse serveur.
class GestiaService {
  const GestiaService({
    required this.deviceId,
    required this.host,
    required this.port,
  });

  static const mdnsType = '_gestia._tcp';

  final String deviceId;
  final String host;
  final int port;
}

/// Annonce et découverte de la caisse serveur via mDNS.
abstract interface class LocalServiceDiscovery {
  Future<void> advertise(GestiaService service);
  Stream<GestiaService> discover();
  Future<void> stop();
}

/// Serveur hébergé par le PC de caisse.
abstract interface class LocalSyncServer {
  Future<int> start({int port = 0});
  Stream<SyncMessage> get incoming;
  Future<void> broadcast(SyncMessage message);
  Future<void> stop();
}

/// Connexion d'un appareil (caisse secondaire, cuisine) au serveur.
abstract interface class LocalSyncClient {
  Future<void> connect(GestiaService service);
  Stream<SyncMessage> get incoming;
  Future<void> send(SyncMessage message);
  Future<void> close();
}
