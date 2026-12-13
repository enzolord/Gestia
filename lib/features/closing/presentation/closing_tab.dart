import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/closing/domain/z_report.dart';
import 'package:gestia/features/closing/domain/z_report_printable.dart';
import 'package:gestia/features/closing/presentation/closing_providers.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';
import 'package:gestia/features/invoicing/presentation/printable_preview_dialog.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/responsible_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Clôture Z : période en cours (rapport X) et clôtures passées.
class ClosingTab extends ConsumerWidget {
  const ClosingTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingZReportProvider).value;
    final reports = ref.watch(zReportsProvider).value ?? const [];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Période en cours (rapport X)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (pending == null)
                  const LinearProgressIndicator()
                else ...[
                  _Amount('Tickets payés', '${pending.ticketCount}'),
                  _Amount('Ventes TTC', formatXaf(pending.grossSalesXaf)),
                  _Amount('Avoirs', formatXaf(pending.refundsXaf)),
                  _Amount('Ventes nettes', formatXaf(pending.netSalesXaf)),
                  _Amount('Annulations', '${pending.cancelledCount}'),
                  if (pending.receptionCount > 0)
                    _Amount(
                      'Réception (${pending.receptionCount})',
                      formatXaf(pending.receptionXaf),
                    ),
                  _Amount(
                    'Espèces encaissées (net)',
                    formatXaf(pending.netCashInXaf),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const Key('z-close'),
                  onPressed: pending == null
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => ZCloseDialog(pending: pending),
                        ),
                  icon: const Icon(Icons.lock_clock),
                  label: const Text('Clôturer (rapport Z)'),
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 24, bottom: 8),
          child: Text(
            'Clôtures',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
        if (reports.isEmpty)
          const EmptyState(
            icon: Icons.lock_clock,
            title: 'Aucune clôture.',
            message:
                'Chaque rapport Z est numéroté, scellé et fige les tickets '
                'qu’il couvre.',
          ),
        for (final z in reports)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.summarize_outlined),
            title: Text(
              z.row.number,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                InvoiceMentions.date(z.row.closedAt),
                '${z.document.ticketCount} ticket(s)',
                'écart ${formatXaf(z.document.cashVarianceXaf)}',
              ].join(' · '),
            ),
            trailing: Text(
              formatXaf(z.row.netSalesXaf),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => PrintablePreviewDialog(
                document: ZReportPrintable.of(
                  z.document,
                  contentHash: z.row.contentHash,
                ),
                fileName: '${z.row.number}.pdf',
                author: z.document.establishment,
              ),
            ),
          ),
      ],
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(label), Text(value)],
    ),
  );
}

/// Comptage de la caisse et confirmation de la clôture.
class ZCloseDialog extends ConsumerStatefulWidget {
  const ZCloseDialog({required this.pending, super.key});

  final ZReportDocument pending;

  @override
  ConsumerState<ZCloseDialog> createState() => _ZCloseDialogState();
}

class _ZCloseDialogState extends ConsumerState<ZCloseDialog> {
  final _float = TextEditingController(text: '0');
  final _counted = TextEditingController();
  String? _staffId;
  String? _error;
  bool _busy = false;

  int get _floatXaf => int.tryParse(_float.text) ?? 0;
  int? get _countedXaf => int.tryParse(_counted.text);

  @override
  void dispose() {
    _float.dispose();
    _counted.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    final counted = _countedXaf;
    final staffId = _staffId;
    if (counted == null || staffId == null) {
      setState(() => _error = 'Indiquez qui clôture et les espèces comptées.');
      return;
    }
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repository = await ref.read(closingRepositoryProvider.future);
      final row = await repository.close(
        closedBy: staffId,
        openingFloatXaf: _floatXaf,
        countedCashXaf: counted,
      );
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Clôture ${row.number} enregistrée.')),
      );
    } on AuthorizationException catch (e) {
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pending;
    final staff = ref.watch(zReportStaffProvider).value ?? const [];
    final expected = _floatXaf + p.netCashInXaf;
    final counted = _countedXaf;
    final error = _error;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return AlertDialog(
      title: const Text('Clôture de caisse (Z)'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ResponsiblePicker(
                candidates: staff,
                value: _staffId,
                onChanged: (id) => setState(() => _staffId = id),
              ),
              TextField(
                key: const Key('z-float'),
                controller: _float,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: const InputDecoration(
                  labelText: 'Fond de caisse (FCFA)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              TextField(
                key: const Key('z-counted'),
                controller: _counted,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                decoration: const InputDecoration(
                  labelText: 'Espèces comptées (FCFA)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              _Amount('Espèces attendues', formatXaf(expected)),
              if (counted != null)
                _Amount('Écart', formatXaf(counted - expected)),
              const SizedBox(height: 12),
              const Text(
                'Une clôture ne peut plus être modifiée ; les tickets '
                'couverts deviennent inaltérables.',
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: TextStyle(color: GestiaPalette.of(context).dangerFg),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('z-confirm'),
          onPressed: _busy ? null : _close,
          child: const Text('Clôturer'),
        ),
      ],
    );
  }
}
