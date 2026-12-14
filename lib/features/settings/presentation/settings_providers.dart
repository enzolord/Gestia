import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/settings/data/device_settings.dart';

final deviceSettingsProvider = FutureProvider<DeviceSettings>((ref) async {
  return DeviceSettings(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

/// Préfixe des tickets de cet appareil. À invalider après modification.
final ticketPrefixProvider = FutureProvider<String>((ref) async {
  final settings = await ref.watch(deviceSettingsProvider.future);
  return await settings.ticketPrefix();
});

/// Minutes d'inactivité avant verrouillage (0 : jamais). À invalider après
/// modification.
final autoLockMinutesProvider = FutureProvider<int>((ref) async {
  final settings = await ref.watch(deviceSettingsProvider.future);
  return await settings.autoLockMinutes();
});
