import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gestia/core/sync/local_network.dart';
import 'package:gestia/core/sync/sync_message.dart';
import 'package:gestia/core/sync/transport/local_transport.dart';

LocalTransport createPlatformTransport({int discoveryPort = 47601}) =>
    IoLocalTransport(discoveryPort: discoveryPort);

/// Réseau local sur `dart:io` : WebSocket pour les échanges, diffusion UDP
/// pour trouver la caisse sans saisir d'adresse IP.
class IoLocalTransport implements LocalTransport {
  const IoLocalTransport({this.discoveryPort = 47601});

  /// Port UDP de l'annonce de la caisse (propre à chaque produit).
  final int discoveryPort;

  @override
  bool get isSupported => true;

  @override
  LocalSyncServer createServer() => WebSocketSyncServer();

  @override
  LocalSyncClient createClient() => const WebSocketSyncClient();

  @override
  LocalServiceDiscovery createDiscovery() =>
      UdpServiceDiscovery(port: discoveryPort);
}

/// Chemin HTTP du point d'entrée WebSocket.
const syncPath = '/gestia/sync';

/// Détecte une connexion morte (Wi-Fi coupé) sans attendre le TCP.
const _pingInterval = Duration(seconds: 10);

class WebSocketSyncConnection implements SyncConnection {
  WebSocketSyncConnection(this._socket, this.peerAddress) {
    _socket.pingInterval = _pingInterval;
    _done = _socket.done.then((_) {}, onError: (_) {});
  }

  final WebSocket _socket;
  late final Future<void> _done;

  @override
  final String peerAddress;

  @override
  late final Stream<SyncMessage> messages = _socket
      .where((data) => data is String)
      .cast<String>()
      .transform(
        StreamTransformer<String, SyncMessage>.fromHandlers(
          handleData: (raw, sink) {
            try {
              sink.add(SyncMessage.decode(raw));
            } on Object {
              // Message illisible : écarté, la connexion continue.
            }
          },
        ),
      )
      .handleError((Object _) {});

  @override
  void send(SyncMessage message) {
    if (_socket.readyState == WebSocket.open) _socket.add(message.encode());
  }

  @override
  Future<void> close() async {
    await _socket.close(WebSocketStatus.normalClosure);
  }

  @override
  Future<void> get done => _done;
}

class WebSocketSyncServer implements LocalSyncServer {
  HttpServer? _server;
  final _connections = StreamController<SyncConnection>.broadcast();

  @override
  Stream<SyncConnection> get connections => _connections.stream;

  @override
  Future<int> start({int port = GestiaService.defaultPort}) async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    server.listen((request) async {
      if (request.uri.path != syncPath ||
          !WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final address = request.connectionInfo?.remoteAddress.address ?? '?';
      final socket = await WebSocketTransformer.upgrade(request);
      _connections.add(WebSocketSyncConnection(socket, address));
    });
    return server.port;
  }

  @override
  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    await _connections.close();
  }
}

class WebSocketSyncClient implements LocalSyncClient {
  const WebSocketSyncClient({this.timeout = const Duration(seconds: 5)});

  final Duration timeout;

  @override
  Future<SyncConnection> connect(String host, int port) async {
    final socket = await WebSocket.connect(
      Uri(scheme: 'ws', host: host, port: port, path: syncPath).toString(),
    ).timeout(timeout);
    return WebSocketSyncConnection(socket, '$host:$port');
  }
}

/// Annonce de la caisse par diffusion UDP sur le réseau local.
///
/// La caisse émet toutes les 2 s `{"gestia":1,"deviceId":...,"port":...}`
/// vers 255.255.255.255 ; les appareils écoutent ce port et se connectent
/// à l'adresse d'où vient le paquet. Aucun greffon natif n'est nécessaire.
class UdpServiceDiscovery implements LocalServiceDiscovery {
  UdpServiceDiscovery({this.port = 47601});

  final int port;
  Timer? _timer;
  RawDatagramSocket? _advertiser;
  RawDatagramSocket? _listener;

  @override
  Future<void> advertise(GestiaService service) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
      ..broadcastEnabled = true;
    _advertiser = socket;
    final beacon = utf8.encode(
      jsonEncode({
        'gestia': 1,
        'deviceId': service.deviceId,
        'port': service.port,
      }),
    );
    void emit() {
      try {
        socket.send(beacon, InternetAddress('255.255.255.255'), port);
      } on SocketException {
        // Pas de réseau pour l'instant : nouvel essai au prochain tic.
      }
    }

    emit();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => emit());
  }

  @override
  Stream<GestiaService> discover() async* {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    _listener = socket;
    await for (final event in socket) {
      if (event != RawSocketEvent.read) continue;
      final datagram = socket.receive();
      if (datagram == null) continue;
      try {
        final json = jsonDecode(utf8.decode(datagram.data));
        if (json is Map<String, Object?> && json['gestia'] == 1) {
          yield GestiaService(
            deviceId: json['deviceId']! as String,
            host: datagram.address.address,
            port: json['port']! as int,
          );
        }
      } on Object {
        // Paquet étranger : ignoré.
      }
    }
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _advertiser?.close();
    _listener?.close();
    _timer = null;
    _advertiser = null;
    _listener = null;
  }
}
