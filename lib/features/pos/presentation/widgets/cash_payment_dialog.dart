import 'package:flutter/services.dart';
import 'package:gestia/app/theme.dart';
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
    final p = GestiaPalette.of(context);
    return AlertDialog(
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      title: Text('Espèces · ${formatXaf(widget.totalXaf)}'),
      content: SizedBox(
        width: 380,
        child: Column(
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
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final amount in CashPaymentDialog.suggestions(
                  widget.totalXaf,
                ))
                  ActionChip(
                    label: Text(formatXaf(amount, withCurrency: false)),
                    backgroundColor: amount == _received ? p.successBg : null,
                    side: BorderSide(
                      color: amount == _received ? p.brand : p.border,
                    ),
                    onPressed: () => _set(amount),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: enough ? p.successBg : p.dangerBg,
                borderRadius: BorderRadius.circular(GestiaRadii.sm + 2),
              ),
              child: Text(
                enough
                    ? 'Monnaie à rendre : ${formatXaf(_change)}'
                    : 'Il manque ${formatXaf(-_change)}',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: enough ? p.successFg : p.dangerFg,
                ),
              ),
            ),
          ],
        ),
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
