import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/presentation/menu_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Import d'une carte collée depuis un tableur (Excel, Google Sheets) ou un
/// fichier texte.
Future<void> showMenuImportDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const MenuImportDialog(),
);

class MenuImportDialog extends ConsumerStatefulWidget {
  const MenuImportDialog({super.key});

  static const example =
      'Catégorie;Article;Prix;Cuisine;Description\n'
      'Plats;Poulet DG;6500;oui;Poulet, plantain mûr, légumes\n'
      'Boissons;Bière 65 cl;1000;non';

  @override
  ConsumerState<MenuImportDialog> createState() => _MenuImportDialogState();
}

class _MenuImportDialogState extends ConsumerState<MenuImportDialog> {
  final _text = TextEditingController();
  MenuImportResult? _result;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final (rows, errors) = MenuImportParser.parse(_text.text);
    final result = _result;
    return AlertDialog(
      title: const Text('Importer ma carte'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Une ligne par article, colonnes séparées par « ; » ou '
                'copiées d’un tableur : catégorie, article, prix, puis '
                'facultatifs « cuisine » (oui/non) et description. Un '
                'article existant (même nom, même catégorie) voit son prix '
                'mis à jour.',
                style: TextStyle(color: p.muted),
              ),
              const SizedBox(height: 8),
              const SelectableText(
                MenuImportDialog.example,
                style: TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('import-text'),
                controller: _text,
                minLines: 6,
                maxLines: 14,
                onChanged: (_) => setState(() => _result = null),
                decoration: const InputDecoration(
                  labelText: 'Collez votre carte ici',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              if (result == null)
                Text(
                  '${rows.length} article${rows.length > 1 ? 's' : ''} prêt'
                  '${rows.length > 1 ? 's' : ''} à importer'
                  '${errors.isEmpty ? '' : ', ${errors.length} ligne(s) à corriger'}.',
                  key: const Key('import-preview'),
                )
              else
                Text(
                  'Import terminé : ${result.summary}.',
                  key: const Key('import-result'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              for (final e in result?.errors ?? errors)
                Text(e.toString(), style: TextStyle(color: p.warningFg)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(result == null ? 'Annuler' : 'Fermer'),
        ),
        if (result == null)
          FilledButton(
            key: const Key('import-run'),
            onPressed: rows.isEmpty || _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final r = await runMenuAction(
                      context,
                      ref,
                      (repo, staff) =>
                          repo.importMenu(_text.text, staffId: staff),
                    );
                    if (!mounted) return;
                    setState(() {
                      _busy = false;
                      _result = r;
                    });
                  },
            child: Text(
              'Importer ${rows.length} article${rows.length > 1 ? 's' : ''}',
            ),
          ),
      ],
    );
  }
}
