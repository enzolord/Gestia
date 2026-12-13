import 'package:flutter/services.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/pos/domain/order_totals.dart';
import 'package:material_ui/material_ui.dart';

/// Saisie du montant reçu en espèces ; renvoie ce montant, ou `null`.
class CashPaymentDialog extends StatefulWidget {
  const CashPaymentDialog({required this.totalXaf, super.key});

  final int totalXaf;

  /// Montants proposés en raccourci : l'appoint, puis les coupures
  /// supérieures courantes (1 000, 2 000, 5 000, 10 000 FCFA).
  static List<int> suggestions(int total) {
    const notes = [1000, 2000, 5000, 10000];
    final values = <int>{total};
    for (final note in notes) {
      final rounded = ((total + note - 1) ~/ note) * note;
      if (rounded > total) values.add(rounded);
    }
    return (values.toList()..sort()).take(4).toList();
  }

  @override
  State<CashPaymentDialog> createState() => _CashPaymentDialogState();
}

class _CashPaymentDialogState extends State<CashPaymentDialog> {
  late final _controller = TextEditingController(text: '${widget.totalXaf}');

  int get _received => int.tryParse(_controller.text) ?? 0;

  int get _change => OrderTotals.changeDueXaf(
    totalXaf: widget.totalXaf,
    receivedXaf: _received,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _set(int amount) => setState(() => _controller.text = '$amount');

  @override
  Widget build(BuildContext context) {
    final enough = _change >= 0;
    return AlertDialog(
      title: Text('Espèces · ${formatXaf(widget.totalXaf)}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(
              labelText: 'Montant reçu',
              suffixText: 'FCFA',
            ),
            style: const TextStyle(fontSize: 24),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final amount in CashPaymentDialog.suggestions(
                widget.totalXaf,
              ))
                ActionChip(
                  label: Text(formatXaf(amount, withCurrency: false)),
                  onPressed: () => _set(amount),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            enough
                ? 'Monnaie à rendre : ${formatXaf(_change)}'
                : 'Il manque ${formatXaf(-_change)}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: enough
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Retour'),
        ),
        FilledButton(
          onPressed: enough ? () => Navigator.of(context).pop(_received) : null,
          child: const Text('Valider le paiement'),
        ),
      ],
    );
  }
}
