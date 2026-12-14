import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
import 'package:gestia/features/pos/presentation/widgets/menu_choice_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Catégories et grille des plats : un appui ajoute le plat au ticket.
class MenuPanel extends ConsumerWidget {
  const MenuPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(posMenuProvider);
    return menu.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Erreur : $error')),
      data: (menu) => menu.isEmpty ? const _EmptyMenu() : _MenuGrid(menu),
    );
  }
}

class _MenuGrid extends ConsumerStatefulWidget {
  const _MenuGrid(this.menu);

  final PosMenu menu;

  @override
  ConsumerState<_MenuGrid> createState() => _MenuGridState();
}

class _MenuGridState extends ConsumerState<_MenuGrid> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Comparaison sans accents ni casse : « ndole » trouve « Ndolé ».
  static String _fold(String s) {
    const from = 'àâäáãéèêëíìîïóòôöõúùûüçñ';
    const to = 'aaaaaeeeeiiiiooooouuuucn';
    final lower = s.toLowerCase();
    final buffer = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      buffer.write(i < 0 ? ch : to[i]);
    }
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.menu;
    final selected = ref.watch(selectedSectionProvider);
    final sectionId = menu.sections.any((s) => s.id == selected)
        ? selected
        : null;
    final query = _fold(_query.trim());
    final items = query.isEmpty
        ? menu.itemsOf(sectionId)
        : menu.items.where((i) => _fold(i.name).contains(query)).toList();
    final order = ref.watch(currentOrderProvider).value;
    final quantities = <String, int>{};
    for (final line in order?.lines ?? const <PosOrderLine>[]) {
      quantities.update(
        line.menuItemId,
        (q) => q + line.quantity,
        ifAbsent: () => line.quantity,
      );
    }
    void select(String? id) {
      ref.read(selectedSectionProvider.notifier).current = id;
      if (_query.isNotEmpty) {
        _search.clear();
        setState(() => _query = '');
      }
    }

    final p = GestiaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Rechercher un plat ou une boisson',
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
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _SectionChip(
                  label: 'Tous',
                  selected: sectionId == null && query.isEmpty,
                  onTap: () => select(null),
                ),
                for (final s in menu.sections)
                  _SectionChip(
                    label: s.name,
                    selected: sectionId == s.id && query.isEmpty,
                    onTap: () => select(s.id),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      'Aucun article ne correspond à « ${_query.trim()} ».',
                      style: TextStyle(color: p.muted, fontSize: 15),
                    ),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 220,
                          mainAxisExtent: 112,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                    itemCount: items.length,
                    itemBuilder: (context, i) => _MenuTile(
                      items[i],
                      quantity: quantities[items[i].id] ?? 0,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionChip extends StatelessWidget {
  const _SectionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    ),
  );
}

class _MenuTile extends ConsumerWidget {
  const _MenuTile(this.item, {required this.quantity});

  final MenuEntry item;

  /// Quantité déjà sur le ticket en cours (0 : aucune).
  final int quantity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final inTicket = quantity > 0;
    return Material(
      color: inTicket ? p.successBg : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(GestiaRadii.md),
        side: BorderSide(
          color: inTicket ? p.brand : p.border,
          width: inTicket ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          unawaited(HapticFeedback.selectionClick());
          if (!item.needsChoice) {
            await addItemToCurrentOrder(context, ref, item.id);
            return;
          }
          final selection = await showMenuChoiceSheet(context, item);
          if (selection == null || !context.mounted) return;
          await addItemToCurrentOrder(
            context,
            ref,
            item.id,
            selection: selection,
          );
        },
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Padding(
                      padding: EdgeInsets.only(right: inTicket ? 28 : 0),
                      child: Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    item.variants.isEmpty
                        ? formatXaf(item.priceXaf)
                        : 'dès ${formatXaf(item.fromPriceXaf)}',
                    style: TextStyle(
                      color: p.brand,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (inTicket)
              Positioned(
                top: 10,
                right: 10,
                child: Semantics(
                  label: '$quantity sur le ticket',
                  excludeSemantics: true,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 26),
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.brand,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$quantity',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMenu extends ConsumerWidget {
  const _EmptyMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyState(
      icon: Icons.restaurant_menu,
      title: 'La carte est vide.',
      message:
          'Saisissez votre carte dans l’onglet « Carte », ou chargez une '
          'carte de démonstration pour essayer la caisse.',
      action: FilledButton.icon(
        onPressed: () async {
          final seeder = await ref.read(demoMenuSeederProvider.future);
          await seeder.seedIfEmpty();
        },
        icon: const Icon(Icons.download),
        label: const Text('Charger la carte de démonstration'),
      ),
    );
  }
}
