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

  test('rejette une version de protocole inconnue', () {
    final raw = jsonEncode({
      'v': 99,
      'type': 'ack',
      'payload': <String, Object?>{},
    });
    expect(() => SyncMessage.decode(raw), throwsFormatException);
  });

  test('rejette un type de message inconnu', () {
    final raw = jsonEncode({
      'v': 1,
      'type': '???',
      'payload': <String, Object?>{},
    });
    expect(() => SyncMessage.decode(raw), throwsFormatException);
  });
}
