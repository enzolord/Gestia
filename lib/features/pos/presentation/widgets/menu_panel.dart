import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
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

class _MenuGrid extends ConsumerWidget {
  const _MenuGrid(this.menu);

  final PosMenu menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedSectionProvider);
    final sectionId = menu.sections.any((s) => s.id == selected)
        ? selected
        : null;
    final items = menu.itemsOf(sectionId);
    void select(String? id) =>
        ref.read(selectedSectionProvider.notifier).current = id;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Tous'),
                selected: sectionId == null,
                onSelected: (_) => select(null),
              ),
              for (final s in menu.sections)
                ChoiceChip(
                  label: Text(s.name),
                  selected: sectionId == s.id,
                  onSelected: (_) => select(s.id),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 220,
                mainAxisExtent: 104,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => _MenuTile(items[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuTile extends ConsumerWidget {
  const _MenuTile(this.item);

  final MenuEntry item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => addItemToCurrentOrder(context, ref, item.id),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                formatXaf(item.priceXaf),
                style: TextStyle(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyMenu extends ConsumerWidget {
  const _EmptyMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.restaurant_menu, size: 48),
            const SizedBox(height: 12),
            const Text(
              'La carte est vide.',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'Chargez une carte de démonstration pour essayer la caisse.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                final seeder = await ref.read(demoMenuSeederProvider.future);
                await seeder.seedIfEmpty();
              },
              icon: const Icon(Icons.download),
              label: const Text('Charger la carte de démonstration'),
            ),
          ],
        ),
      ),
    );
  }
}
