import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:material_ui/material_ui.dart';

/// Choix du moyen de paiement ; renvoie la méthode, ou `null`.
class PaymentMethodDialog extends StatelessWidget {
  const PaymentMethodDialog({required this.totalXaf, super.key});

  final int totalXaf;

  static const List<(PaymentMethod, String, IconData)> _options = [
    (PaymentMethod.cash, 'Espèces', Icons.payments_outlined),
    (PaymentMethod.orangeMoney, 'Orange Money', Icons.phone_android),
    (PaymentMethod.mtnMobileMoney, 'MTN MoMo', Icons.phone_iphone),
    (PaymentMethod.roomCharge, 'Sur la chambre', Icons.hotel_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return AlertDialog(
      title: Text('Encaisser · ${formatXaf(totalXaf)}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (method, label, icon) in _options)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    alignment: Alignment.centerLeft,
                    side: BorderSide(color: p.border),
                  ),
                  icon: Icon(icon),
                  label: Text(label, style: const TextStyle(fontSize: 18)),
                  onPressed: () => Navigator.of(context).pop(method),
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
      ],
    );
  }
}
