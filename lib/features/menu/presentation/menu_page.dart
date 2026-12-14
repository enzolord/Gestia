import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/presentation/item_editor_page.dart';
import 'package:gestia/features/menu/presentation/menu_actions.dart';
import 'package:gestia/features/menu/presentation/menu_import_dialog.dart';
import 'package:gestia/features/menu/presentation/menu_providers.dart';
import 'package:gestia/features/menu/presentation/option_group_editor.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
import 'package:gestia/features/staff/presentation/responsible_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Module carte : articles et prix, variantes, options et suppléments,
/// catégories, ruptures, import d'une carte existante.
class MenuPage extends ConsumerWidget {
  const MenuPage({super.key});

  static const path = '/carte';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(menuCatalogProvider);
    return catalog.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Erreur : $error')),
      data: (catalog) => DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const _EditorBar(),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
                Tab(
                  child: Badge(
                    isLabelVisible: catalog.unavailableCount > 0,
                    label: Text('${catalog.unavailableCount}'),
                    offset: const Offset(14, -6),
                    child: const Text('Articles'),
                  ),
                ),
                const Tab(text: 'Catégories'),
                const Tab(text: 'Options et suppléments'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _ItemsTab(catalog),
                  _CategoriesTab(catalog),
                  _OptionGroupsTab(catalog),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Qui modifie la carte : responsable pour le contenu et les prix, caisse
/// ou cuisine pour signaler une rupture.
class _EditorBar extends ConsumerWidget {
  const _EditorBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(menuStaffProvider).value ?? const [];
    final editor = ref.watch(menuEditorIdProvider);
    if (editor == null && staff.length == 1) {
      // Un seul compte autorisé : il est choisi d'office.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (ref.read(menuEditorIdProvider) == null) {
          ref.read(menuEditorIdProvider.notifier).current = staff.single.id;
        }
      });
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: ResponsiblePicker(
              candidates: staff,
              value: editor,
              onChanged: (id) =>
                  ref.read(menuEditorIdProvider.notifier).current = id,
            ),
          ),
          FilledButton.icon(
            key: const Key('menu-add-item'),
            onPressed: () => openItemEditor(context),
            icon: const Icon(Icons.add),
            label: const Text('Article'),
          ),
          OutlinedButton.icon(
            key: const Key('menu-import'),
            onPressed: () => showMenuImportDialog(context),
            icon: const Icon(Icons.upload_file),
            label: const Text('Importer'),
          ),
        ],
      ),
    );
  }
}

// --- Articles ----------------------------------------------------------------

class _ItemsTab extends ConsumerStatefulWidget {
  const _ItemsTab(this.catalog);

  final MenuCatalog catalog;

  @override
  ConsumerState<_ItemsTab> createState() => _ItemsTabState();
}

class _ItemsTabState extends ConsumerState<_ItemsTab> {
  final _search = TextEditingController();
  String _query = '';
  bool _onlyUnavailable = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    if (catalog.isEmpty) {
      return _EmptyMenu(hasCategories: catalog.categories.isNotEmpty);
    }
    final query = MenuRules.fold(_query);
    bool matches(MenuItemDetails i) =>
        (!_onlyUnavailable || !i.isAvailable) &&
        (query.isEmpty || MenuRules.fold(i.name).contains(query));
    final p = GestiaPalette.of(context);
    final children = <Widget>[];
    for (final c in catalog.categories) {
      final items = catalog.itemsOf(c.id).where(matches).toList();
      if (items.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            '${c.name} (${items.length})',
            style: TextStyle(
              color: p.muted,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              letterSpacing: 0.4,
            ),
          ),
        ),
      );
      for (final (index, item) in items.indexed) {
        children.add(
          _ItemTile(
            item,
            catalog: catalog,
            canMoveUp: index > 0 && query.isEmpty && !_onlyUnavailable,
            canMoveDown:
                index < items.length - 1 && query.isEmpty && !_onlyUnavailable,
          ),
        );
      }
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('menu-search'),
                  controller: _search,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Rechercher un article',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Effacer la recherche',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _search.clear();
                              setState(() => _query = '');
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilterChip(
                key: const Key('menu-only-unavailable'),
                label: Text('En rupture (${catalog.unavailableCount})'),
                selected: _onlyUnavailable,
                onSelected: (v) => setState(() => _onlyUnavailable = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: children.isEmpty
              ? Center(
                  child: Text(
                    'Aucun article ne correspond.',
                    style: TextStyle(color: p.muted),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: children,
                ),
        ),
      ],
    );
  }
}

enum _ItemAction { edit, duplicate, up, down, remove }

class _ItemTile extends ConsumerWidget {
  const _ItemTile(
    this.item, {
    required this.catalog,
    required this.canMoveUp,
    required this.canMoveDown,
  });

  final MenuItemDetails item;
  final MenuCatalog catalog;
  final bool canMoveUp;
  final bool canMoveDown;

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    _ItemAction action,
  ) async {
    switch (action) {
      case _ItemAction.edit:
        await openItemEditor(context, itemId: item.id);
      case _ItemAction.duplicate:
        await runMenuAction(
          context,
          ref,
          (r, staff) => r.duplicateItem(item.id, staffId: staff),
          success: '« ${item.name} » copié.',
        );
      case _ItemAction.up:
        await runMenuAction(
          context,
          ref,
          (r, staff) => r.moveItem(item.id, -1, staffId: staff),
        );
      case _ItemAction.down:
        await runMenuAction(
          context,
          ref,
          (r, staff) => r.moveItem(item.id, 1, staffId: staff),
        );
      case _ItemAction.remove:
        final ok = await confirmMenuAction(
          context,
          title: 'Retirer « ${item.name} » ?',
          message:
              'L’article disparaît de la caisse. Les tickets passés gardent '
              'son nom et son prix. Le retrait est inscrit au journal '
              'd’audit.',
          confirm: 'Retirer',
        );
        if (!ok || !context.mounted) return;
        await runMenuAction(
          context,
          ref,
          (r, staff) => r.archiveItem(item.id, staffId: staff),
          success: '« ${item.name} » retiré de la carte.',
        );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final price = item.hasVariants
        ? 'dès ${formatXaf(item.fromPriceXaf)}'
        : formatXaf(item.priceXaf);
    final groups = [
      for (final id in item.optionGroupIds) ?catalog.group(id)?.name,
    ];
    final details = [
      price,
      if (item.hasVariants)
        '${item.variants.length} variante${item.variants.length > 1 ? 's' : ''}',
      if (groups.isNotEmpty) groups.join(', '),
      if (!item.sendToKitchen) 'hors cuisine',
    ].join(' · ');
    final ratio = item.foodCostRatio;
    return ListTile(
      key: Key('menu-item-${item.id}'),
      onTap: () => openItemEditor(context, itemId: item.id),
      title: Text(
        item.name,
        style: TextStyle(
          decoration: item.isAvailable ? null : TextDecoration.lineThrough,
          color: item.isAvailable ? null : p.muted,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(details),
          if (ratio != null)
            Text(
              'Coût matière ${formatXaf(item.recipeCostXaf!)} '
              '(${(ratio * 100).round()} %)',
              style: TextStyle(
                color: ratio > 0.4 ? p.warningFg : p.muted,
                fontSize: 12,
              ),
            ),
          if (item.missingIngredients.isNotEmpty)
            Text(
              'Stock insuffisant : ${item.missingIngredients.join(', ')}',
              style: TextStyle(color: p.warningFg, fontSize: 12),
            ),
        ],
      ),
      isThreeLine: ratio != null || item.missingIngredients.isNotEmpty,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: item.isAvailable ? 'En vente' : 'En rupture',
            child: Switch(
              key: Key('menu-available-${item.id}'),
              value: item.isAvailable,
              onChanged: (v) => runMenuAction(
                context,
                ref,
                (r, staff) => r.setItemAvailability(
                  item.id,
                  available: v,
                  staffId: staff,
                ),
              ),
            ),
          ),
          PopupMenuButton<_ItemAction>(
            key: Key('menu-item-actions-${item.id}'),
            tooltip: 'Actions',
            onSelected: (a) => _onAction(context, ref, a),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: _ItemAction.edit,
                child: Text('Modifier'),
              ),
              const PopupMenuItem(
                value: _ItemAction.duplicate,
                child: Text('Dupliquer'),
              ),
              if (canMoveUp)
                const PopupMenuItem(
                  value: _ItemAction.up,
                  child: Text('Monter'),
                ),
              if (canMoveDown)
                const PopupMenuItem(
                  value: _ItemAction.down,
                  child: Text('Descendre'),
                ),
              const PopupMenuItem(
                value: _ItemAction.remove,
                child: Text('Retirer de la carte'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyMenu extends ConsumerWidget {
  const _EmptyMenu({required this.hasCategories});

  final bool hasCategories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyState(
      icon: Icons.restaurant_menu,
      title: 'La carte est vide.',
      message:
          'Ajoutez vos plats un par un, collez votre carte depuis un '
          'tableur, ou chargez la carte de démonstration pour essayer.',
      action: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: () => openItemEditor(context),
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un article'),
          ),
          OutlinedButton.icon(
            onPressed: () => showMenuImportDialog(context),
            icon: const Icon(Icons.upload_file),
            label: const Text('Importer ma carte'),
          ),
          if (!hasCategories)
            TextButton(
              key: const Key('menu-load-demo'),
              onPressed: () async {
                final seeder = await ref.read(demoMenuSeederProvider.future);
                await seeder.seedIfEmpty();
              },
              child: const Text('Carte de démonstration'),
            ),
        ],
      ),
    );
  }
}

// --- Catégories --------------------------------------------------------------

class _CategoriesTab extends ConsumerWidget {
  const _CategoriesTab(this.catalog);

  final MenuCatalog catalog;

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await _askName(context, title: 'Nouvelle catégorie');
    if (name == null || !context.mounted) return;
    await runMenuAction(
      context,
      ref,
      (r, staff) => r.createCategory(name, staffId: staff),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = catalog.categories;
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('menu-add-category'),
              onPressed: () => _create(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Nouvelle catégorie'),
            ),
          ),
        ),
        if (categories.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Aucune catégorie. Créez-en une (Plats, Boissons…) avant '
              'd’ajouter des articles.',
            ),
          ),
        for (final (index, c) in categories.indexed)
          ListTile(
            key: Key('menu-category-${c.id}'),
            title: Text(c.name),
            subtitle: Text(
              '${c.itemCount} article${c.itemCount > 1 ? 's' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Monter',
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: index == 0
                      ? null
                      : () => runMenuAction(
                          context,
                          ref,
                          (r, s) => r.moveCategory(c.id, -1, staffId: s),
                        ),
                ),
                IconButton(
                  tooltip: 'Descendre',
                  icon: const Icon(Icons.arrow_downward),
                  onPressed: index == categories.length - 1
                      ? null
                      : () => runMenuAction(
                          context,
                          ref,
                          (r, s) => r.moveCategory(c.id, 1, staffId: s),
                        ),
                ),
                IconButton(
                  tooltip: 'Renommer',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    final name = await _askName(
                      context,
                      title: 'Renommer la catégorie',
                      initial: c.name,
                    );
                    if (name == null || !context.mounted) return;
                    await runMenuAction(
                      context,
                      ref,
                      (r, s) => r.renameCategory(c.id, name, staffId: s),
                    );
                  },
                ),
                IconButton(
                  key: Key('menu-category-remove-${c.id}'),
                  tooltip: 'Retirer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final withItems = c.itemCount > 0;
                    final ok = await confirmMenuAction(
                      context,
                      title: 'Retirer « ${c.name} » ?',
                      message: withItems
                          ? 'Ses ${c.itemCount} article(s) seront aussi '
                                'retirés de la carte (journal d’audit).'
                          : 'La catégorie est vide.',
                      confirm: 'Retirer',
                    );
                    if (!ok || !context.mounted) return;
                    await runMenuAction(
                      context,
                      ref,
                      (r, s) => r.archiveCategory(
                        c.id,
                        staffId: s,
                        withItems: withItems,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Saisie d'un nom dans une boîte de dialogue ; `null` si annulée.
Future<String?> _askName(
  BuildContext context, {
  required String title,
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('menu-name-field'),
        controller: controller,
        autofocus: true,
        maxLength: MenuLimits.categoryNameLength,
        decoration: const InputDecoration(labelText: 'Nom'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('menu-name-ok'),
          onPressed: () => Navigator.pop(context, controller.text),
          child: const Text('Valider'),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

// --- Options -----------------------------------------------------------------

class _OptionGroupsTab extends ConsumerWidget {
  const _OptionGroupsTab(this.catalog);

  final MenuCatalog catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Accompagnements au choix, suppléments, cuisson… Un groupe se '
            'rattache à autant d’articles que vous voulez ; la caisse le '
            'propose à chaque vente.',
            style: TextStyle(color: p.muted),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const Key('menu-add-group'),
              onPressed: () => showOptionGroupEditor(context),
              icon: const Icon(Icons.add),
              label: const Text('Nouveau groupe'),
            ),
          ),
        ),
        for (final g in catalog.optionGroups)
          ExpansionTile(
            key: Key('menu-group-${g.id}'),
            title: Text(g.name),
            subtitle: Text(
              '${g.ruleLabel} · ${g.options.length} choix · '
              '${g.usedBy} article${g.usedBy > 1 ? 's' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Modifier',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => showOptionGroupEditor(context, group: g),
                ),
                IconButton(
                  tooltip: 'Retirer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await confirmMenuAction(
                      context,
                      title: 'Retirer « ${g.name} » ?',
                      message:
                          'Le groupe ne sera plus proposé sur les '
                          '${g.usedBy} article(s) qui l’utilisent.',
                      confirm: 'Retirer',
                    );
                    if (!ok || !context.mounted) return;
                    await runMenuAction(
                      context,
                      ref,
                      (r, s) => r.archiveOptionGroup(g.id, staffId: s),
                    );
                  },
                ),
              ],
            ),
            children: [
              for (final o in g.options)
                SwitchListTile(
                  dense: true,
                  title: Text(o.name),
                  subtitle: o.priceDeltaXaf > 0
                      ? Text('+ ${formatXaf(o.priceDeltaXaf)}')
                      : const Text('Sans supplément'),
                  value: o.isAvailable,
                  onChanged: (v) => runMenuAction(
                    context,
                    ref,
                    (r, s) =>
                        r.setOptionAvailability(o.id, available: v, staffId: s),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
