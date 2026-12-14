import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/transport/local_transport_stub.dart'
    if (dart.library.io) 'package:gestia/core/sync/transport/local_transport_io.dart'
    as impl;

/// Fabrique des briques réseau de la plateforme courante.
///
/// Sur le web (pas de sockets), [isSupported] est faux : l'appareil reste
/// en mode hors ligne et garde toutes ses ventes en local.
abstract interface class LocalTransport {
  bool get isSupported;
  LocalSyncServer createServer();
  LocalSyncClient createClient();
  LocalServiceDiscovery createDiscovery();
}

/// [discoveryPort] : port UDP de l'annonce, propre à chaque produit Gestia.
LocalTransport createLocalTransport({int discoveryPort = 47601}) =>
    impl.createPlatformTransport(discoveryPort: discoveryPort);
