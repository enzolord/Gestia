import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/payments/data/drift_mobile_money_repository.dart';
import 'package:gestia/features/payments/data/sandbox_mobile_money_gateway.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';
import 'package:gestia/features/payments/data/saspay_mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money_repository.dart';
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

/// Accès aux opérateurs : SasPay dès qu'une clé est saisie dans les
/// réglages de la caisse, sinon l'opérateur simulé (démonstration,
/// formation, tests). Voir `docs/adr/0007`.
final mobileMoneyGatewayProvider = Provider<MobileMoneyGateway>((ref) {
  final config = ref.watch(sasPayConfigProvider).value;
  if (config == null) return SandboxMobileMoneyGateway();
  return SasPayMobileMoneyGateway(config: config);
});

/// Vrai tant que la caisse encaisse avec l'opérateur simulé.
final mobileMoneySimulatedProvider = Provider<bool>(
  (ref) => ref.watch(mobileMoneyGatewayProvider) is SandboxMobileMoneyGateway,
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
