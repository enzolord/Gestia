import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_repository.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Libellé du type de commande, côté interface.
String orderTypeLabel(OrderType type) => switch (type) {
  OrderType.dineIn => 'Sur place',
  OrderType.takeaway => 'À emporter',
  OrderType.delivery => 'Livraison',
};

/// Exécute une action de caisse et affiche l'erreur métier éventuelle.
Future<T?> runPosAction<T>(
  BuildContext context,
  WidgetRef ref,
  Future<T> Function(PosRepository repository) action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final repository = await ref.read(posRepositoryProvider.future);
    return await action(repository);
  } on PosException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

/// Ajoute un article au ticket courant, en ouvrant un ticket « sur place »
/// si aucun n'est sélectionné.
Future<void> addItemToCurrentOrder(
  BuildContext context,
  WidgetRef ref,
  String menuItemId, {
  MenuSelection selection = const MenuSelection(),
}) async {
  await runPosAction(context, ref, (repository) async {
    var orderId = ref.read(currentOrderIdProvider);
    if (orderId == null) {
      orderId = await repository.openOrder(type: OrderType.dineIn);
      ref.read(currentOrderIdProvider.notifier).current = orderId;
    }
    await repository.addItem(orderId, menuItemId, selection: selection);
  });
}
