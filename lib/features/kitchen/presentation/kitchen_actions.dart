import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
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

/// Couleurs d'une étape (maquette V1) : en-tête du bon, bouton et
/// pastille. Tirées de la palette du thème pour rester lisibles en clair
/// comme en sombre (contraste ≥ 4,5:1, vérifié par les tests).
({
  Color header,
  Color onHeader,
  Color button,
  Color onButton,
  Color chip,
  Color onChip,
})
kitchenStatusColors(KitchenStatus status, GestiaPalette p) => switch (status) {
  KitchenStatus.pending => (
    header: p.ink,
    onHeader: p.surface,
    button: p.ink,
    onButton: p.surface,
    // L'en-tête « À préparer » est très contrasté : en pastille on reste
    // discret.
    chip: p.border,
    onChip: p.ink,
  ),
  KitchenStatus.preparing => (
    header: p.warningBg,
    onHeader: p.warningFg,
    button: p.warningFg,
    onButton: p.warningBg,
    chip: p.warningBg,
    onChip: p.warningFg,
  ),
  KitchenStatus.ready || KitchenStatus.served => (
    header: p.successBg,
    onHeader: p.successFg,
    button: p.brandStrong,
    onButton: p.successBg,
    chip: p.successBg,
    onChip: p.successFg,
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
