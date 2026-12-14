import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/transport/local_transport.dart';

LocalTransport createPlatformTransport({int discoveryPort = 47601}) =>
    const _UnsupportedTransport();

class _UnsupportedTransport implements LocalTransport {
  const _UnsupportedTransport();

  @override
  bool get isSupported => false;

  @override
  LocalSyncServer createServer() => throw UnsupportedError(_message);

  @override
  LocalSyncClient createClient() => throw UnsupportedError(_message);

  @override
  LocalServiceDiscovery createDiscovery() => throw UnsupportedError(_message);

  static const _message = 'Réseau local indisponible sur cette plateforme.';
}
