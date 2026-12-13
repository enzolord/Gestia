import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/kitchen/domain/kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Libellé d'une étape, côté interface.
String kitchenStatusLabel(KitchenStatus status) => switch (status) {
  KitchenStatus.pending => 'À préparer',
  KitchenStatus.preparing => 'En cours',
  KitchenStatus.ready => 'Prêt',
  KitchenStatus.served => 'Servi',
};

/// Bouton principal d'un bon selon son étape la moins avancée.
String kitchenTicketAction(KitchenStatus status) => switch (status) {
  KitchenStatus.pending => 'Commencer',
  KitchenStatus.preparing => 'Tout est prêt',
  KitchenStatus.ready || KitchenStatus.served => 'Servi',
};

/// Exécute une action de cuisine et affiche l'erreur métier éventuelle.
Future<void> runKitchenAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(KitchenRepository repository) action,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action(ref.read(kitchenRepositoryProvider));
  } on KitchenException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}
