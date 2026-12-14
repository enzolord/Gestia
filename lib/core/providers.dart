import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/database/connection/connection.dart';
import 'package:gestia/core/database/outbox_recorder.dart';
import 'package:gestia/core/device/device_identity.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';

/// Fournisseurs transverses. Les tests les remplacent via `overrides`.

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final idGeneratorProvider = Provider<IdGenerator>(
  (ref) => const UuidV7Generator(),
);

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(
    openGestiaConnection(name: ref.watch(editionProvider).databaseName),
  );
  ref.onDispose(db.close);
  return db;
});

final outboxRecorderProvider = Provider<OutboxRecorder>(
  (ref) =>
      OutboxRecorder(ref.watch(databaseProvider), ref.watch(clockProvider)),
);

final deviceIdentityProvider = Provider<DeviceIdentity>(
  (ref) => DeviceIdentity(
    ref.watch(databaseProvider),
    ref.watch(idGeneratorProvider),
  ),
);

final deviceIdProvider = FutureProvider<String>(
  (ref) => ref.watch(deviceIdentityProvider).deviceId(),
);

/// Modifications locales pas encore synchronisées (indicateur hors ligne).
final pendingSyncCountProvider = StreamProvider<int>(
  (ref) => ref.watch(outboxRecorderProvider).watchPendingCount(),
);
