import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/sync/sync_message.dart';

void main() {
  test('HelloMessage fait un aller-retour JSON', () {
    const message = HelloMessage(deviceId: 'd1', schemaVersion: 1);
    final decoded = SyncMessage.decode(message.encode());
    expect(decoded, isA<HelloMessage>());
    decoded as HelloMessage;
    expect(decoded.deviceId, 'd1');
    expect(decoded.schemaVersion, 1);
  });

  test('ChangeBatchMessage conserve les modifications', () {
    const message = ChangeBatchMessage(
      changes: [
        SyncChange(
          seq: 7,
          table: 'customers',
          entityId: 'c1',
          operation: 'upsert',
          data: {'fullName': 'Awa'},
        ),
      ],
    );
    final decoded = SyncMessage.decode(message.encode()) as ChangeBatchMessage;
    expect(decoded.changes.single.seq, 7);
    expect(decoded.changes.single.data['fullName'], 'Awa');
  });

  test('AckMessage fait un aller-retour JSON', () {
    final decoded = SyncMessage.decode(
      const AckMessage(seqs: [1, 2]).encode(),
    ) as AckMessage;
    expect(decoded.seqs, [1, 2]);
  });

  test('rejette une enveloppe de version inconnue', () {
    final raw = jsonEncode({
      'v': 99,
      'type': 'ack',
      'payload': <String, Object?>{},
    });
    expect(() => SyncMessage.decode(raw), throwsFormatException);
  });

  test('ignore un type de message d’une version plus récente', () {
    final raw = jsonEncode({
      'v': 1,
      'type': 'kitchen_ping',
      'payload': {'x': 1},
    });
    expect(SyncMessage.decode(raw), isA<UnknownMessage>());
  });

  test('un hello sans négociation est lu comme protocole 1', () {
    final raw = jsonEncode({
      'v': 1,
      'type': 'hello',
      'payload': {'deviceId': 'd1', 'schemaVersion': 1, 'inconnu': true},
    });
    final hello = SyncMessage.decode(raw) as HelloMessage;
    expect((hello.minProtocol, hello.maxProtocol, hello.cursor), (1, 1, 0));
  });

  test('welcome, reject et ack détaillé font un aller-retour JSON', () {
    final welcome = SyncMessage.decode(
      const WelcomeMessage(
        serverDeviceId: 's',
        protocol: 2,
        schemaVersion: 3,
      ).encode(),
    ) as WelcomeMessage;
    expect((welcome.serverDeviceId, welcome.protocol), ('s', 2));

    final reject = SyncMessage.decode(
      const RejectMessage(
        code: RejectCode.badNetworkKey,
        reason: 'non',
      ).encode(),
    ) as RejectMessage;
    expect(reject.code, RejectCode.badNetworkKey);

    final ack = SyncMessage.decode(
      const AckMessage(seqs: [1, 2], rejected: {2: 'clos'}).encode(),
    ) as AckMessage;
    expect(ack.rejected, {2: 'clos'});
  });

  group('négociation du protocole', () {
    test('retient la plus haute version commune', () {
      expect(
        SyncProtocol.negotiate(peerMin: 1, peerMax: 99),
        SyncProtocol.current,
      );
    });

    test('échoue sans version commune', () {
      expect(SyncProtocol.negotiate(peerMin: 1, peerMax: 1), isNull);
      expect(SyncProtocol.negotiate(peerMin: 50, peerMax: 60), isNull);
    });
  });
}
