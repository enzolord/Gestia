import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/inventory_repository.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Exécute une action de stock et affiche l'erreur métier éventuelle.
/// Renvoie `true` si l'action a réussi.
Future<bool> runInventoryAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(InventoryRepository repository) action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final repository = await ref.read(inventoryRepositoryProvider.future);
    await action(repository);
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } on InventoryException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

/// Lit une quantité saisie (`1,5` ou `1.5`) ; `null` si invalide.
double? parseQuantity(String text) {
  final value = double.tryParse(
    text.trim().replaceAll(' ', '').replaceAll(',', '.'),
  );
  return value == null || !value.isFinite ? null : value;
}

/// Lit un montant entier en FCFA ; `null` si vide ou invalide.
int? parseXaf(String text) => int.tryParse(text.replaceAll(RegExp(r'\s'), ''));
