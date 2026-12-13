import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/inventory/domain/inventory.dart';
import 'package:gestia/features/inventory/presentation/inventory_actions.dart';
import 'package:gestia/features/inventory/presentation/inventory_providers.dart';
import 'package:material_ui/material_ui.dart';

/// `13/12/2026 16:30`, heure locale.
String formatDateTime(DateTime at) {
  final d = at.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

/// Inventaires physiques et rapports d'écarts.
class CountsTab extends ConsumerWidget {
  const CountsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(inventoryCountsProvider);
    final hasStock =
        (ref.watch(stockLevelsProvider).value ?? const []).isNotEmpty;
    return Scaffold(
      floatingActionButton: hasStock
          ? FloatingActionButton.extended(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const CountEntryPage()),
              ),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Nouvel inventaire'),
            )
          : null,
      body: counts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erreur : $error')),
        data: (list) => list.isEmpty
            ? const EmptyState(
                icon: Icons.fact_check_outlined,
                title: 'Aucun inventaire pour le moment.',
                message:
                    'Comptez votre stock réel : Gestia le compare à la '
                    'consommation théorique des ventes et chiffre le coulage.',
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _CountCard(count: list[i]),
                  ),
                ),
              ),
      ),
    );
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard({required this.count});

  final InventoryCountSummary count;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final v = count.varianceValueXaf;
    final note = count.note;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => InventoryReportPage(countId: count.id),
          ),
        ),
        title: Text(
          'Inventaire du ${formatDateTime(count.countedAt)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${count.itemCount} ingrédient(s) compté(s)'
          '${note == null ? '' : ' · $note'}',
        ),
        trailing: Text(
          v == 0 ? 'Aucun écart' : formatXaf(v),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: v < 0 ? p.dangerFg : p.successFg,
          ),
        ),
      ),
    );
  }
}

/// Saisie d'un inventaire : quantité réellement comptée par ingrédient.
/// Un champ laissé vide n'est pas compté.
class CountEntryPage extends ConsumerStatefulWidget {
  const CountEntryPage({super.key});

  @override
  ConsumerState<CountEntryPage> createState() => _CountEntryPageState();
}

class _CountEntryPageState extends ConsumerState<CountEntryPage> {
  final _controllers = <String, TextEditingController>{};
  final _note = TextEditingController();
  bool _saving = false;

  TextEditingController _controller(String id) =>
      _controllers.putIfAbsent(id, TextEditingController.new);

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final counted = <String, double>{};
    for (final MapEntry(key: id, value: c) in _controllers.entries) {
      if (c.text.trim().isEmpty) continue;
      final q = parseQuantity(c.text);
      if (q == null || q < 0) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Une quantité saisie est invalide.')),
        );
        return;
      }
      counted[id] = q;
    }
    setState(() => _saving = true);
    String? countId;
    final ok = await runInventoryAction(
      context,
      ref,
      (r) async => countId = await r.recordCount(counted, note: _note.text),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok && countId != null) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => InventoryReportPage(countId: countId!),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(stockLevelsProvider).value ?? const [];
    final p = GestiaPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nouvel inventaire'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _submit,
              child: const Text('Valider'),
            ),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'Comptez le stock réel et saisissez les quantités. Les '
                'ingrédients laissés vides ne sont pas comptés. Le stock '
                'théorique n’est pas affiché pour ne pas influencer le '
                'comptage.',
                style: TextStyle(color: p.muted),
              ),
              const SizedBox(height: 12),
              for (final s in stock)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    key: ValueKey('count-${s.id}'),
                    controller: _controller(s.id),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: s.name,
                      suffixText: s.unit.symbol,
                    ),
                  ),
                ),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Remarque (facultatif)',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rapport d'écarts : consommation théorique contre stock réel.
class InventoryReportPage extends ConsumerWidget {
  const InventoryReportPage({required this.countId, super.key});

  final String countId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(inventoryReportProvider(countId));
    return Scaffold(
      appBar: AppBar(title: const Text('Rapport d’écarts')),
      body: report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erreur : $error')),
        data: (r) => _ReportView(report: r),
      ),
    );
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({required this.report});

  final InventoryReport report;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final start = report.periodStart;
    final rate = report.shrinkageRate;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              start == null
                  ? 'Période : jusqu’au ${formatDateTime(report.countedAt)}'
                  : 'Période : du ${formatDateTime(start)} au '
                        '${formatDateTime(report.countedAt)}',
              style: TextStyle(color: p.muted),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Kpi(
                  label: 'Coulage (manques)',
                  value: formatXaf(report.shrinkageValueXaf),
                  danger: report.shrinkageValueXaf > 0,
                ),
                _Kpi(
                  label: 'Taux de coulage',
                  value: rate == null
                      ? '-'
                      : '${(rate * 100).toStringAsFixed(1)} %',
                  danger: rate != null && rate > 0.05,
                ),
                _Kpi(
                  label: 'Consommation théorique',
                  value: formatXaf(report.soldValueXaf),
                ),
                _Kpi(
                  label: 'Écart net',
                  value: formatXaf(report.netVarianceValueXaf),
                  danger: report.netVarianceValueXaf < 0,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Card(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Ingrédient')),
                    DataColumn(label: Text('Entrées'), numeric: true),
                    DataColumn(label: Text('Ventes'), numeric: true),
                    DataColumn(label: Text('Pertes'), numeric: true),
                    DataColumn(label: Text('Théorique'), numeric: true),
                    DataColumn(label: Text('Compté'), numeric: true),
                    DataColumn(label: Text('Écart'), numeric: true),
                    DataColumn(label: Text('Valeur'), numeric: true),
                  ],
                  rows: [
                    for (final l in report.lines)
                      DataRow(
                        cells: [
                          DataCell(Text(l.name)),
                          DataCell(Text(formatQuantity(l.purchased, l.unit))),
                          DataCell(Text(formatQuantity(l.sold, l.unit))),
                          DataCell(Text(formatQuantity(l.wasted, l.unit))),
                          DataCell(Text(formatQuantity(l.expected, l.unit))),
                          DataCell(Text(formatQuantity(l.counted, l.unit))),
                          DataCell(
                            Text(
                              formatQuantity(l.variance, l.unit),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: l.variance < 0
                                    ? p.dangerFg
                                    : l.variance > 0
                                    ? p.successFg
                                    : null,
                              ),
                            ),
                          ),
                          DataCell(Text(formatXaf(l.varianceValueXaf))),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Écart = compté − théorique. Un écart négatif est une perte non '
              'déclarée (coulage) : portions trop généreuses, oublis de '
              'saisie, vol. Le stock a été corrigé sur les quantités comptées.',
              style: TextStyle(color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, this.danger = false});

  final String label;
  final String value;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return Container(
      width: 200,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: danger ? p.dangerBg : p.surface,
        border: Border.all(color: danger ? p.dangerBg : p.border),
        borderRadius: BorderRadius.circular(GestiaRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: danger ? p.dangerFg : p.muted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: danger ? p.dangerFg : p.ink,
            ),
          ),
        ],
      ),
    );
  }
}
