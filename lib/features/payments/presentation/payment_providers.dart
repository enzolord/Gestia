import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/payments/data/drift_mobile_money_repository.dart';
import 'package:gestia/features/payments/data/manual_mobile_money_gateway.dart';
import 'package:gestia/features/payments/data/sandbox_mobile_money_gateway.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';
import 'package:gestia/features/payments/data/saspay_mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money_repository.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/domain/saspay_config.dart';

/// Coffre de l'appareil pour les secrets (remplacé dans les tests).
final secretStoreProvider = Provider<SecretStore>(
  (ref) => const PlatformSecretStore(),
);

final sasPayConfigStoreProvider = Provider<SasPayConfigStore>(
  (ref) => SasPayConfigStore(ref.watch(secretStoreProvider)),
);

/// Réglages SasPay de cet appareil, `null` tant qu'aucune clé n'est saisie.
final sasPayConfigProvider =
    AsyncNotifierProvider<SasPayConfigController, SasPayConfig?>(
      SasPayConfigController.new,
    );

class SasPayConfigController extends AsyncNotifier<SasPayConfig?> {
  @override
  Future<SasPayConfig?> build() => ref.watch(sasPayConfigStoreProvider).load();

  Future<void> save(SasPayConfig config) async {
    await ref.read(sasPayConfigStoreProvider).save(config);
    state = AsyncData(config);
  }

  Future<void> clear() async {
    await ref.read(sasPayConfigStoreProvider).clear();
    state = const AsyncData(null);
  }
}

/// Mode d'encaissement Mobile Money de cet appareil.
final mobileMoneyChannelProvider =
    AsyncNotifierProvider<MobileMoneyChannelController, MobileMoneyChannel>(
      MobileMoneyChannelController.new,
    );

class MobileMoneyChannelController extends AsyncNotifier<MobileMoneyChannel> {
  @override
  Future<MobileMoneyChannel> build() =>
      ref.watch(sasPayConfigStoreProvider).loadChannel();

  Future<void> select(MobileMoneyChannel channel) async {
    await ref.read(sasPayConfigStoreProvider).saveChannel(channel);
    state = AsyncData(channel);
  }
}

/// Mode réellement appliqué : SasPay sans clé retombe en démonstration.
final effectiveMobileMoneyChannelProvider = Provider<MobileMoneyChannel>((ref) {
  final channel =
      ref.watch(mobileMoneyChannelProvider).value ?? MobileMoneyChannel.demo;
  if (channel == MobileMoneyChannel.sasPay &&
      ref.watch(sasPayConfigProvider).value == null) {
    return MobileMoneyChannel.demo;
  }
  return channel;
});

/// Accès aux opérateurs selon le mode choisi dans les réglages de la
/// caisse. Voir `docs/adr/0007`.
final mobileMoneyGatewayProvider = Provider<MobileMoneyGateway>((ref) {
  return switch (ref.watch(effectiveMobileMoneyChannelProvider)) {
    MobileMoneyChannel.demo => SandboxMobileMoneyGateway(),
    MobileMoneyChannel.manual => const ManualMobileMoneyGateway(),
    MobileMoneyChannel.sasPay => SasPayMobileMoneyGateway(
      config: ref.watch(sasPayConfigProvider).value!,
    ),
  };
});

/// Vrai tant que la caisse encaisse avec l'opérateur simulé.
final mobileMoneySimulatedProvider = Provider<bool>(
  (ref) =>
      ref.watch(effectiveMobileMoneyChannelProvider) == MobileMoneyChannel.demo,
);

final mobileMoneyRepositoryProvider = FutureProvider<MobileMoneyRepository>((
  ref,
) async {
  return DriftMobileMoneyRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
    gateway: ref.watch(mobileMoneyGatewayProvider),
  );
});

/// Références à vérifier et paiements refusés par l'opérateur.
final mobileMoneyAttentionProvider =
    StreamProvider<List<MobileMoneyTransaction>>((ref) async* {
      final repository = await ref.watch(mobileMoneyRepositoryProvider.future);
      yield* repository.watchNeedingAttention();
    });
