import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/channels/data/channel_sync_service.dart';
import 'package:gestia/features/channels/data/drift_channel_repository.dart';
import 'package:gestia/features/channels/domain/channel_sync.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:gestia/features/network/network_controller.dart';

final channelRepositoryProvider = FutureProvider<DriftChannelRepository>((
  ref,
) async {
  return DriftChannelRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
    hotel: await ref.watch(hotelRepositoryProvider.future),
  );
});

final icalFetcherProvider = Provider<IcalFetcher>((ref) => HttpIcalFetcher());

/// Hébergement simulé tant que le cloud n'est pas choisi (APDP).
final calendarPublisherProvider = Provider<CalendarPublisher>(
  (ref) => InMemoryCalendarPublisher(),
);

final channelSyncServiceProvider = FutureProvider<ChannelSyncService>((
  ref,
) async {
  return ChannelSyncService(
    repository: await ref.watch(channelRepositoryProvider.future),
    fetcher: ref.watch(icalFetcherProvider),
    publisher: ref.watch(calendarPublisherProvider),
    clock: ref.watch(clockProvider),
  );
});

final channelFeedsProvider = StreamProvider<List<ChannelFeed>>((ref) async* {
  final repository = await ref.watch(channelRepositoryProvider.future);
  yield* repository.watchFeeds();
});

/// Synchronisation en arrière-plan des canaux, chaque minute, sur la caisse
/// principale seulement (une tablette cliente reçoit les réservations
/// importées par le réseau local, sans doublon).
final channelSyncRunnerProvider = Provider<void>((ref) {
  final role = ref.watch(
    networkControllerProvider.select((s) => s.config.role),
  );
  if (role == NetworkRole.client) return;
  Future<void> tick() async {
    try {
      final service = await ref.read(channelSyncServiceProvider.future);
      await service.syncDue();
    } on Object {
      // Les échecs sont notés sur chaque lien ; la caisse n'est jamais
      // interrompue.
    }
  }

  final timer = Timer.periodic(const Duration(minutes: 1), (_) => tick());
  ref.onDispose(timer.cancel);
});
