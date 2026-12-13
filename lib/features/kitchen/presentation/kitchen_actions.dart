import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/kitchen/domain/kitchen_repository.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Libellé d'une étape, côté interface.
String kitchenStatusLabel(KitchenStatus status) => switch (status) {
  KitchenStatus.pending => 'À préparer',
  KitchenStatus.preparing => 'En cours',
  KitchenStatus.ready => 'Prêt à servir',
  KitchenStatus.served => 'Servi',
};

/// Bouton principal d'un bon selon son étape la moins avancée.
String kitchenTicketAction(KitchenStatus status) => switch (status) {
  KitchenStatus.pending => 'Commencer',
  KitchenStatus.preparing => 'Marquer prêt',
  KitchenStatus.ready || KitchenStatus.served => 'Servi',
};

/// Couleurs d'une étape (maquette V1) : en-tête du bon et bouton.
({Color header, Color onHeader, Color button}) kitchenStatusColors(
  KitchenStatus status,
) => switch (status) {
  KitchenStatus.pending => (
    header: const Color(0xFF1C1F1A),
    onHeader: Colors.white,
    button: const Color(0xFF1C1F1A),
  ),
  KitchenStatus.preparing => (
    header: const Color(0xFFFFE8C2),
    onHeader: const Color(0xFF6B3500),
    button: const Color(0xFFB85A00),
  ),
  KitchenStatus.ready || KitchenStatus.served => (
    header: const Color(0xFFE3F3EA),
    onHeader: const Color(0xFF155C39),
    button: const Color(0xFF1F7A4D),
  ),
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
