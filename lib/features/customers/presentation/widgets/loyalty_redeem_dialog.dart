import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:material_ui/material_ui.dart';

/// Propose d'utiliser les points du client à l'encaissement. Renvoie le
/// nombre de points utilisés (0 pour aucun), ou `null` si on annule.
class LoyaltyRedeemDialog extends StatelessWidget {
  const LoyaltyRedeemDialog({
    required this.program,
    required this.balance,
    required this.totalXaf,
    super.key,
  });

  final LoyaltyProgram program;
  final int balance;
  final int totalXaf;

  @override
  Widget build(BuildContext context) {
    final points = program.maxRedeemable(balance: balance, totalXaf: totalXaf);
    final discount = program.discountXaf(points);
    return AlertDialog(
      title: const Text('Utiliser les points ?'),
      content: Text(
        'Le client a $balance points. En utiliser $points réduit le ticket '
        'de ${formatXaf(discount)} : reste ${formatXaf(totalXaf - discount)}.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(0),
          child: const Text('Non, garder les points'),
        ),
        FilledButton(
          key: const Key('loyalty-redeem'),
          onPressed: () => Navigator.of(context).pop(points),
          child: Text('Utiliser $points pts'),
        ),
      ],
    );
  }
}
