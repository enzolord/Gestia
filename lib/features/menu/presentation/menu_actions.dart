import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/domain/menu_repository.dart';
import 'package:gestia/features/menu/presentation/menu_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Exécute une modification de la carte au nom du membre choisi en haut de
/// l'écran, et affiche l'erreur métier éventuelle. Renvoie `null` en cas
/// d'échec.
Future<T?> runMenuAction<T>(
  BuildContext context,
  WidgetRef ref,
  Future<T> Function(MenuRepository repository, String staffId) action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final staffId = ref.read(menuEditorIdProvider);
  if (staffId == null) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Choisissez d’abord qui fait la modification (en haut de l’écran).',
        ),
      ),
    );
    return null;
  }
  try {
    final repository = await ref.read(menuRepositoryProvider.future);
    final result = await action(repository, staffId);
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return result;
  } on MenuException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

/// Demande confirmation avant une action ; `true` si confirmée.
Future<bool> confirmMenuAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('confirm'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Lit un prix saisi (`6 500` → 6500) ; `null` si illisible.
int? parsePriceInput(String text) =>
    text.trim().isEmpty ? null : MenuImportParser.parsePrice(text);
