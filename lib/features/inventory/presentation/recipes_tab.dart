import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/presentation/inventory_actions.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Coût matière au-delà duquel un plat est signalé (repère courant en
/// restauration : 30 à 35 % du prix de vente).
const foodCostWarningRate = 0.35;

/// Fiches techniques : ingrédients consommés par article vendu, coût
/// matière et part du prix de vente.
class RecipesTab extends ConsumerWidget {
  const RecipesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipes = ref.watch(recipesProvider);
    return recipes.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Erreur : $error')),
      data: (list) => list.isEmpty
          ? const EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'La carte est vide.',
              message: 'Les articles de la carte apparaîtront ici.',
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _RecipeCard(recipe: list[i]),
                ),
              ),
            ),
    );
  }
}

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({required this.recipe});

  final MenuRecipe recipe;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final rate = recipe.foodCostRate;
    final empty = recipe.ingredients.isEmpty;
    final high = rate != null && rate > foodCostWarningRate;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => RecipeDialog(menuItemId: recipe.menuItemId),
        ),
        title: Text(
          recipe.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          empty
              ? 'Aucune fiche technique : la vente ne déduit rien du stock.'
              : recipe.ingredients
                    .map(
                      (i) => '${i.name} ${formatQuantity(i.quantity, i.unit)}',
                    )
                    .join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: empty ? p.warningFg : p.muted),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatXaf(recipe.priceXaf),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (!empty && rate != null)
              Text(
                'Coût ${formatXaf(recipe.costXaf)} · '
                '${(rate * 100).round()} %',
                style: TextStyle(
                  fontSize: 12,
                  color: high ? p.dangerFg : p.successFg,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Édition de la fiche technique d'un article.
class RecipeDialog extends ConsumerStatefulWidget {
  const RecipeDialog({required this.menuItemId, super.key});

  final String menuItemId;

  @override
  ConsumerState<RecipeDialog> createState() => _RecipeDialogState();
}

class _RecipeDialogState extends ConsumerState<RecipeDialog> {
  final _quantity = TextEditingController();
  String? _stockItemId;
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final stockItemId = _stockItemId;
    final quantity = parseQuantity(_quantity.text);
    if (stockItemId == null || quantity == null || quantity <= 0) {
      setState(() => _error = 'Choisissez un ingrédient et une quantité.');
      return;
    }
    final ok = await runInventoryAction(
      context,
      ref,
      (r) => r.setRecipeIngredient(
        menuItemId: widget.menuItemId,
        stockItemId: stockItemId,
        quantity: quantity,
      ),
    );
    if (ok && mounted) {
      setState(() {
        _stockItemId = null;
        _error = null;
        _quantity.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipe = ref
        .watch(recipesProvider)
        .value
        ?.where((r) => r.menuItemId == widget.menuItemId)
        .firstOrNull;
    final stock = ref.watch(stockLevelsProvider).value ?? const [];
    if (recipe == null) return const SizedBox.shrink();
    final used = {for (final i in recipe.ingredients) i.stockItemId};
    final available = stock.where((s) => !used.contains(s.id)).toList();
    final unit = stock.where((s) => s.id == _stockItemId).firstOrNull?.unit;
    return AlertDialog(
      title: Text('Fiche technique · ${recipe.name}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Quantités pour une portion vendue. Coût matière : '
              '${formatXaf(recipe.costXaf)} pour ${formatXaf(recipe.priceXaf)}.',
            ),
            const SizedBox(height: 8),
            for (final i in recipe.ingredients)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(i.name),
                subtitle: Text(
                  '${formatQuantity(i.quantity, i.unit)} · '
                  '${formatXaf(i.costXaf)}',
                ),
                trailing: IconButton(
                  tooltip: 'Retirer ${i.name}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => runInventoryAction(
                    context,
                    ref,
                    (r) => r.removeRecipeIngredient(i.id),
                  ),
                ),
              ),
            const Divider(),
            if (available.isEmpty)
              const Text(
                'Tous les ingrédients sont déjà dans la fiche. Ajoutez-en '
                'depuis l’onglet Stock.',
              )
            else ...[
              DropdownButtonFormField<String>(
                key: ValueKey(_stockItemId ?? 'none'),
                initialValue: _stockItemId,
                decoration: const InputDecoration(labelText: 'Ingrédient'),
                items: [
                  for (final s in available)
                    DropdownMenuItem(value: s.id, child: Text(s.name)),
                ],
                onChanged: (id) => setState(() => _stockItemId = id),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: unit == null
                      ? 'Quantité par portion'
                      : 'Quantité par portion (${unit.symbol})',
                  errorText: _error,
                ),
                onSubmitted: (_) => _add(),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Terminé'),
        ),
      ],
    );
  }
}
