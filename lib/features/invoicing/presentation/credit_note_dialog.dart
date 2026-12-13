import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/invoicing/data/drift_credit_note_repository.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/presentation/invoicing_providers.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/responsible_picker.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Quantités encore remboursables d'une facture.
final FutureProviderFamily<Map<int, int>, String> _remainingProvider =
    FutureProvider.autoDispose.family<Map<int, int>, String>((
      ref,
      invoiceId,
    ) async {
      ref.watch(creditNotesProvider);
      final repository = await ref.watch(creditNoteRepositoryProvider.future);
      return await repository.remainingQuantities(invoiceId);
    });

/// Émission d'un avoir sur une facture : articles repris, motif, moyen de
/// remboursement, retour en stock, responsable qui autorise.
class CreditNoteDialog extends ConsumerStatefulWidget {
  const CreditNoteDialog({required this.invoice, super.key});

  final IssuedInvoice invoice;

  @override
  ConsumerState<CreditNoteDialog> createState() => _CreditNoteDialogState();
}

class _CreditNoteDialogState extends ConsumerState<CreditNoteDialog> {
  final _reason = TextEditingController();
  final _quantities = <int, int>{};
  PaymentMethod _method = PaymentMethod.cash;
  bool _restock = false;
  String? _staffId;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _issue() async {
    final staffId = _staffId;
    if (staffId == null) {
      setState(() => _error = 'Choisissez le responsable qui autorise.');
      return;
    }
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final repository = await ref.read(creditNoteRepositoryProvider.future);
      final row = await repository.issue(
        invoiceId: widget.invoice.row.id,
        quantities: _quantities,
        reason: _reason.text,
        refundMethod: _method,
        authorizedBy: staffId,
        restock: _restock,
      );
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Avoir ${row.number} émis : rembourser '
            '${formatXaf(row.totalInclTaxXaf)} (${_method.label}).',
          ),
        ),
      );
    } on Object catch (e) {
      if (e is! InvoicingException && e is! AuthorizationException) rethrow;
      setState(() {
        _error = '$e';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final doc = widget.invoice.document;
    final remaining =
        ref.watch(_remainingProvider(widget.invoice.row.id)).value ?? const {};
    final staff = ref.watch(creditNoteStaffProvider).value ?? const [];
    final total = _quantities.entries.fold(
      0,
      (s, e) => s + e.value * doc.lines[e.key].unitPriceXaf,
    );
    final error = _error;
    return AlertDialog(
      title: Text('Avoir sur ${widget.invoice.row.number}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, line) in doc.lines.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(line.name),
                  subtitle: Text(
                    '${formatXaf(line.unitPriceXaf)} · '
                    '${remaining[i] ?? 0} remboursable(s)',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove),
                        onPressed: (_quantities[i] ?? 0) == 0
                            ? null
                            : () => setState(
                                () => _quantities[i] = _quantities[i]! - 1,
                              ),
                      ),
                      Text('${_quantities[i] ?? 0}'),
                      IconButton(
                        key: Key('credit-add-$i'),
                        icon: const Icon(Icons.add),
                        onPressed: (_quantities[i] ?? 0) >= (remaining[i] ?? 0)
                            ? null
                            : () => setState(
                                () =>
                                    _quantities[i] = (_quantities[i] ?? 0) + 1,
                              ),
                      ),
                    ],
                  ),
                ),
              TextField(
                key: const Key('credit-reason'),
                controller: _reason,
                decoration: const InputDecoration(labelText: 'Motif *'),
              ),
              DropdownButtonFormField<PaymentMethod>(
                initialValue: _method,
                decoration: const InputDecoration(labelText: 'Remboursement'),
                items: [
                  for (final m in DriftCreditNoteRepository.refundMethods)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (m) => setState(() => _method = m ?? _method),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _restock,
                onChanged: (v) => setState(() => _restock = v ?? false),
                title: const Text('Remettre les articles en stock'),
                subtitle: const Text('Plats non préparés, boissons fermées'),
              ),
              ResponsiblePicker(
                candidates: staff,
                value: _staffId,
                onChanged: (id) => setState(() => _staffId = id),
              ),
              const SizedBox(height: 12),
              Text(
                'Total de l’avoir : ${formatXaf(total)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (_method != PaymentMethod.cash)
                const Text(
                  'Le transfert Mobile Money se fait depuis le compte '
                  'marchand ; l’avoir en garde la trace.',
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
          key: const Key('credit-confirm'),
          onPressed: _busy || total == 0 ? null : _issue,
          child: const Text('Émettre l’avoir'),
        ),
      ],
    );
  }
}
