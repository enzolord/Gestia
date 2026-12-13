import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Caisse : met le ticket sur la note d'un client en séjour. Renvoie la
/// réservation choisie une fois le ticket rattaché, sinon `null`.
class RoomChargeDialog extends ConsumerWidget {
  const RoomChargeDialog({
    required this.orderId,
    required this.totalXaf,
    super.key,
  });

  final String orderId;
  final int totalXaf;

  Future<void> _charge(
    BuildContext context,
    WidgetRef ref,
    Reservation stay,
  ) async {
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.chargeOrderToRoom(orderId, stay.id),
    );
    if (ok) navigator.pop(stay);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guests = ref.watch(inHouseProvider).value ?? const <Reservation>[];
    return AlertDialog(
      title: Text('Sur la chambre · ${formatXaf(totalXaf)}'),
      content: SizedBox(
        width: 380,
        child: guests.isEmpty
            ? const Text('Aucun client en séjour.')
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final g in guests)
                    ListTile(
                      leading: CircleAvatar(
                        child: Text(
                          g.roomNumber,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      title: Text(g.guestName),
                      subtitle: Text('Départ ${formatDay(g.stay.departure)}'),
                      onTap: () => _charge(context, ref, g),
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
