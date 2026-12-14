import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/presentation/menu_actions.dart';
import 'package:gestia/features/menu/presentation/menu_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Ouvre la fiche d'un article ([itemId] nul : nouvel article).
Future<void> openItemEditor(BuildContext context, {String? itemId}) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => ItemEditorPage(itemId: itemId),
      ),
    );

/// Fiche d'un article : nom, catégorie, prix ou variantes, description,
/// envoi en cuisine, disponibilité, groupes d'options, coût matière.
class ItemEditorPage extends ConsumerStatefulWidget {
  const ItemEditorPage({this.itemId, super.key});

  final String? itemId;

  @override
  ConsumerState<ItemEditorPage> createState() => _ItemEditorPageState();
}

class _VariantRow {
  _VariantRow({
    this.id,
    String name = '',
    String price = '',
    this.available = true,
  }) : name = TextEditingController(text: name),
       price = TextEditingController(text: price);

  final String? id;
  final TextEditingController name;
  final TextEditingController price;
  bool available;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

class _ItemEditorPageState extends ConsumerState<ItemEditorPage> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _description = TextEditingController();
  final _variants = <_VariantRow>[];
  final _groupIds = <String>[];
  String? _categoryId;
  bool _sendToKitchen = true;
  bool _available = true;
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    for (final v in _variants) {
      v.dispose();
    }
    super.dispose();
  }

  void _load(MenuCatalog catalog) {
    if (_loaded) return;
    _loaded = true;
    final item = widget.itemId == null ? null : catalog.item(widget.itemId!);
    if (item == null) {
      _categoryId = catalog.categories.firstOrNull?.id;
      return;
    }
    _name.text = item.name;
    _price.text = '${item.priceXaf}';
    _description.text = item.description ?? '';
    _categoryId = item.categoryId;
    _sendToKitchen = item.sendToKitchen;
    _available = item.isAvailable;
    _groupIds.addAll(item.optionGroupIds);
    for (final v in item.variants) {
      _variants.add(
        _VariantRow(
          id: v.id,
          name: v.name,
          price: '${v.priceXaf}',
          available: v.isAvailable,
        ),
      );
    }
  }

  MenuItemDraft? _draft() {
    final categoryId = _categoryId;
    if (categoryId == null) {
      setState(() => _error = 'Choisissez une catégorie (onglet Catégories).');
      return null;
    }
    final variants = <VariantDraft>[];
    for (final v in _variants) {
      final price = parsePriceInput(v.price.text);
      if (price == null) {
        setState(
          () => _error =
              'Indiquez le prix de la variante « ${v.name.text.trim()} ».',
        );
        return null;
      }
      variants.add(
        VariantDraft(
          id: v.id,
          name: v.name.text,
          priceXaf: price,
          isAvailable: v.available,
        ),
      );
    }
    final price = variants.isEmpty ? parsePriceInput(_price.text) : 0;
    if (price == null) {
      setState(() => _error = 'Indiquez un prix en FCFA (ex. 6 500).');
      return null;
    }
    return MenuItemDraft(
      id: widget.itemId,
      categoryId: categoryId,
      name: _name.text,
      priceXaf: price,
      description: _description.text,
      sendToKitchen: _sendToKitchen,
      isAvailable: _available,
      variants: variants,
      optionGroupIds: [..._groupIds],
    );
  }

  Future<void> _save() async {
    final draft = _draft();
    if (draft == null) return;
    try {
      draft.validated();
    } on MenuException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final id = await runMenuAction(
      context,
      ref,
      (r, staff) => r.saveItem(draft, staffId: staff),
      success: widget.itemId == null
          ? 'Article ajouté.'
          : 'Article enregistré.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (id != null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(menuCatalogProvider).value;
    if (catalog == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    _load(catalog);
    final item = widget.itemId == null ? null : catalog.item(widget.itemId!);
    final p = GestiaPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.itemId == null ? 'Nouvel article' : 'Modifier l’article',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              key: const Key('item-save'),
              onPressed: _saving ? null : _save,
              child: const Text('Enregistrer'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    key: const Key('item-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              TextField(
                key: const Key('item-name'),
                controller: _name,
                maxLength: MenuLimits.itemNameLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nom de l’article',
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const Key('item-category'),
                initialValue: _categoryId,
                decoration: const InputDecoration(labelText: 'Catégorie'),
                items: [
                  for (final c in catalog.categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
              const SizedBox(height: 16),
              if (_variants.isEmpty)
                TextField(
                  key: const Key('item-price'),
                  controller: _price,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Prix de vente',
                    suffixText: 'FCFA',
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('item-description'),
                controller: _description,
                maxLength: MenuLimits.descriptionLength,
                maxLines: 3,
                minLines: 1,
                decoration: const InputDecoration(
                  labelText: 'Description (facultatif)',
                  hintText: 'Ingrédients, allergènes, piment…',
                ),
              ),
              SwitchListTile(
                key: const Key('item-kitchen'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Envoyer en cuisine'),
                subtitle: const Text(
                  'Désactivez pour ce qui est servi au bar (boissons…).',
                ),
                value: _sendToKitchen,
                onChanged: (v) => setState(() => _sendToKitchen = v),
              ),
              SwitchListTile(
                key: const Key('item-available'),
                contentPadding: EdgeInsets.zero,
                title: const Text('En vente'),
                subtitle: const Text(
                  'Désactivez en cas de rupture : l’article disparaît de la '
                  'caisse sans être supprimé.',
                ),
                value: _available,
                onChanged: (v) => setState(() => _available = v),
              ),
              const Divider(height: 32),
              const _SectionTitle(
                'Variantes',
                help:
                    'Tailles ou formats vendus à des prix différents (Demi / '
                    'Entier, 33 cl / 65 cl). La caisse demande laquelle.',
              ),
              for (final (index, v) in _variants.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          key: Key('variant-name-$index'),
                          controller: v.name,
                          decoration: const InputDecoration(
                            labelText: 'Variante',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          key: Key('variant-price-$index'),
                          controller: v.price,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Prix',
                            suffixText: 'FCFA',
                          ),
                        ),
                      ),
                      Tooltip(
                        message: v.available ? 'En vente' : 'En rupture',
                        child: Switch(
                          value: v.available,
                          onChanged: (on) => setState(() => v.available = on),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Retirer la variante',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          if (_variants.length == 1 && _price.text.isEmpty) {
                            _price.text = v.price.text;
                          }
                          _variants.removeAt(index).dispose();
                        }),
                      ),
                    ],
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('variant-add'),
                  onPressed: () => setState(() {
                    _variants.add(
                      _VariantRow(price: _variants.isEmpty ? _price.text : ''),
                    );
                  }),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une variante'),
                ),
              ),
              const Divider(height: 32),
              _SectionTitle(
                'Options et suppléments',
                help: catalog.optionGroups.isEmpty
                    ? 'Créez d’abord des groupes (accompagnements, suppléments…) '
                          'dans l’onglet « Options et suppléments ».'
                    : 'Groupes proposés à la caisse pour cet article.',
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in catalog.optionGroups)
                    FilterChip(
                      key: Key('item-group-${g.id}'),
                      label: Text('${g.name} · ${g.ruleLabel}'),
                      selected: _groupIds.contains(g.id),
                      onSelected: (on) => setState(() {
                        on ? _groupIds.add(g.id) : _groupIds.remove(g.id);
                      }),
                    ),
                ],
              ),
              if (item != null) ...[
                const Divider(height: 32),
                const _SectionTitle(
                  'Coût matière',
                  help:
                      'Calculé depuis la fiche technique (Stocks > Fiches '
                      'techniques) et le dernier prix d’achat des ingrédients.',
                ),
                if (item.recipeCostXaf == null)
                  Text(
                    'Pas encore de fiche technique pour cet article.',
                    style: TextStyle(color: p.muted),
                  )
                else ...[
                  Text(
                    'Coût ${formatXaf(item.recipeCostXaf!)} · marge brute '
                    '${formatXaf(item.grossMarginXaf!)}'
                    '${item.foodCostRatio == null ? '' : ' · ratio ${(item.foodCostRatio! * 100).round()} %'}',
                  ),
                  if (item.missingIngredients.isNotEmpty)
                    Text(
                      'Stock insuffisant : ${item.missingIngredients.join(', ')}',
                      style: TextStyle(color: p.warningFg),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.help});

  final String title;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          if (help != null) Text(help!, style: TextStyle(color: p.muted)),
        ],
      ),
    );
  }
}
