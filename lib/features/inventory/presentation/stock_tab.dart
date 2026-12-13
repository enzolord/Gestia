import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/domain/stock_enums.dart';
import 'package:gestia/features/inventory/presentation/inventory_actions.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Niveaux de stock, alertes et saisie des entrées et pertes.
class StockTab extends ConsumerWidget {
  const StockTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(stockLevelsProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => const StockItemDialog(),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Ingrédient'),
      ),
      body: stock.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erreur : $error')),
        data: (items) => items.isEmpty
            ? const EmptyState(
                icon: Icons.inventory_2_outlined,
                title: 'Aucun ingrédient pour le moment.',
                message:
                    'Ajoutez vos ingrédients, puis leurs quantités dans les '
                    'fiches techniques : chaque vente les déduira du stock.',
              )
            : _StockList(items: items),
      ),
    );
  }
}

class _StockList extends StatelessWidget {
  const _StockList({required this.items});

  final List<StockLevel> items;

  @override
  Widget build(BuildContext context) {
    final toRestock = items.where((i) => i.needsRestock).toList();
    final value = items.fold(0, (sum, i) => sum + i.valueXaf);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Chip(label: 'Valeur du stock', value: formatXaf(value)),
                _Chip(
                  label: 'À commander',
                  value: '${toRestock.length}',
                  alert: toRestock.isNotEmpty,
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final item in [
              ...toRestock,
              ...items.where((i) => !i.needsRestock),
            ])
              _StockCard(item: item),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.value, this.alert = false});

  final String label;
  final String value;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: alert ? p.dangerBg : p.surface,
        border: Border.all(color: alert ? p.dangerBg : p.border),
        borderRadius: BorderRadius.circular(GestiaRadii.md),
      ),
      child: Text.rich(
        TextSpan(
          text: '$label  ',
          style: TextStyle(color: alert ? p.dangerFg : p.muted),
          children: [
            TextSpan(
              text: value,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: alert ? p.dangerFg : p.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockCard extends ConsumerWidget {
  const _StockCard({required this.item});

  final StockLevel item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final (bg, fg, label) = switch (item.status) {
      StockStatus.out => (p.dangerBg, p.dangerFg, 'Rupture'),
      StockStatus.low => (p.warningBg, p.warningFg, 'Stock bas'),
      StockStatus.ok => (p.successBg, p.successFg, 'OK'),
    };
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
        title: Text(
          item.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          'Seuil ${formatQuantity(item.alertThreshold, item.unit)}'
          ' · ${formatXaf(item.unitCostXaf)} / ${item.unit.symbol}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatQuantity(item.quantity, item.unit),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            PopupMenuButton<_StockAction>(
              tooltip: 'Actions',
              onSelected: (action) => _onAction(context, ref, action),
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: _StockAction.purchase,
                  child: Text('Entrée (achat)'),
                ),
                PopupMenuItem(
                  value: _StockAction.waste,
                  child: Text('Déclarer une perte'),
                ),
                PopupMenuItem(
                  value: _StockAction.edit,
                  child: Text('Modifier'),
                ),
                PopupMenuItem(
                  value: _StockAction.archive,
                  child: Text('Archiver'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    _StockAction action,
  ) async {
    switch (action) {
      case _StockAction.purchase || _StockAction.waste:
        await showDialog<void>(
          context: context,
          builder: (_) => StockMovementDialog(
            item: item,
            isPurchase: action == _StockAction.purchase,
          ),
        );
      case _StockAction.edit:
        await showDialog<void>(
          context: context,
          builder: (_) => StockItemDialog(item: item),
        );
      case _StockAction.archive:
        await runInventoryAction(
          context,
          ref,
          (r) => r.archiveItem(item.id),
          success: '${item.name} archivé.',
        );
    }
  }
}

enum _StockAction { purchase, waste, edit, archive }

/// Création ([item] nul) ou modification d'un ingrédient.
class StockItemDialog extends ConsumerStatefulWidget {
  const StockItemDialog({this.item, super.key});

  final StockLevel? item;

  @override
  ConsumerState<StockItemDialog> createState() => _StockItemDialogState();
}

class _StockItemDialogState extends ConsumerState<StockItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  late final _threshold = TextEditingController(
    text: widget.item == null
        ? ''
        : formatQuantity(
            widget.item!.alertThreshold,
            widget.item!.unit,
          ).split(' ').first,
  );
  late final _cost = TextEditingController(
    text: widget.item?.unitCostXaf.toString(),
  );
  late StockUnit _unit = widget.item?.unit ?? StockUnit.kg;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _threshold.dispose();
    _cost.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final threshold = _threshold.text.trim().isEmpty
        ? 0.0
        : parseQuantity(_threshold.text);
    final cost = _cost.text.trim().isEmpty ? 0 : parseXaf(_cost.text);
    if (threshold == null || cost == null) {
      setState(() => _error = 'Seuil ou coût invalide.');
      return;
    }
    final item = widget.item;
    final ok = await runInventoryAction(
      context,
      ref,
      (r) => item == null
          ? r.createItem(
              name: _name.text,
              unit: _unit,
              alertThreshold: threshold,
              unitCostXaf: cost,
            )
          : r.updateItem(
              item.id,
              name: _name.text,
              alertThreshold: threshold,
              unitCostXaf: cost,
            ),
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.item != null;
    return AlertDialog(
      title: Text(editing ? 'Modifier l’ingrédient' : 'Nouvel ingrédient'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: !editing,
              decoration: const InputDecoration(labelText: 'Nom'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<StockUnit>(
              initialValue: _unit,
              decoration: const InputDecoration(labelText: 'Unité'),
              items: [
                for (final u in StockUnit.values)
                  DropdownMenuItem(value: u, child: Text(u.symbol)),
              ],
              // L'unité est figée après création : changer d'unité fausserait
              // l'historique des mouvements.
              onChanged: editing
                  ? null
                  : (u) => setState(() => _unit = u ?? _unit),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _threshold,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Seuil d’alerte (${_unit.symbol})',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _cost,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Coût par ${_unit.symbol} (FCFA)',
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Enregistrer')),
      ],
    );
  }
}

/// Saisie d'une entrée de marchandise ou d'une perte.
class StockMovementDialog extends ConsumerStatefulWidget {
  const StockMovementDialog({
    required this.item,
    required this.isPurchase,
    super.key,
  });

  final StockLevel item;
  final bool isPurchase;

  @override
  ConsumerState<StockMovementDialog> createState() =>
      _StockMovementDialogState();
}

class _StockMovementDialogState extends ConsumerState<StockMovementDialog> {
  final _quantity = TextEditingController();
  late final _cost = TextEditingController(
    text: widget.item.unitCostXaf.toString(),
  );
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final quantity = parseQuantity(_quantity.text);
    final cost = parseXaf(_cost.text);
    if (quantity == null || quantity <= 0) {
      setState(() => _error = 'Quantité invalide.');
      return;
    }
    final item = widget.item;
    final ok = await runInventoryAction(
      context,
      ref,
      (r) => widget.isPurchase
          ? r.recordPurchase(
              item.id,
              quantity,
              unitCostXaf: cost,
              note: _note.text,
            )
          : r.recordWaste(item.id, quantity, note: _note.text),
      success: widget.isPurchase ? 'Entrée enregistrée.' : 'Perte enregistrée.',
    );
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final unit = widget.item.unit.symbol;
    return AlertDialog(
      title: Text(
        '${widget.isPurchase ? 'Entrée' : 'Perte'} · ${widget.item.name}',
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _quantity,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Quantité ($unit)',
                errorText: _error,
              ),
            ),
            if (widget.isPurchase) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _cost,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Prix d’achat par $unit (FCFA)',
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: InputDecoration(
                labelText: widget.isPurchase
                    ? 'Fournisseur, facture (facultatif)'
                    : 'Motif : périmé, casse... (facultatif)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Enregistrer')),
      ],
    );
  }
}
