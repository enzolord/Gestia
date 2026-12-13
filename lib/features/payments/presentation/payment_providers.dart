import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/payments/data/drift_mobile_money_repository.dart';
import 'package:gestia/features/payments/data/sandbox_mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money_repository.dart';

/// Accès aux opérateurs. En V1, opérateur simulé : les connecteurs MTN MoMo
/// et Orange Money le remplaceront, avec des identifiants lus dans la
/// configuration de la caisse serveur (voir `docs/adr/0005`).
final mobileMoneyGatewayProvider = Provider<MobileMoneyGateway>(
  (ref) => SandboxMobileMoneyGateway(),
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
