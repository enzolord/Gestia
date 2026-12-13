import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/folio_printable.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:gestia/features/hotel/presentation/widgets/reservation_sheet.dart';
import 'package:gestia/features/invoicing/presentation/invoicing_providers.dart';
import 'package:gestia/features/invoicing/presentation/printable_preview_dialog.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:material_ui/material_ui.dart';

/// Note unique du séjour : hébergement, tickets mis sur la chambre,
/// paiements, solde ; encaissement et départ.
class FolioSheet extends ConsumerWidget {
  const FolioSheet({required this.reservationId, super.key});

  final String reservationId;

  static Future<void> show(BuildContext context, String reservationId) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FolioSheet(reservationId: reservationId),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folio = ref.watch(folioProvider(reservationId)).value;
    if (folio == null) {
      return const SizedBox(
        height: 200,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final r = folio.reservation;
    final p = GestiaPalette.of(context);
    final inHouse = r.status == ReservationStatus.checkedIn;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Note · chambre ${r.roomNumber}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${r.guestName} · ${formatStay(r)} · ${r.status.label}',
              style: TextStyle(color: p.muted),
            ),
            const Divider(height: 28),
            for (final c in folio.charges) _Line(c.label, c.amountXaf),
            _Line('Total', folio.totalXaf, bold: true),
            const SizedBox(height: 12),
            for (final x in folio.payments)
              _Line(
                '${x.method.label}'
                '${x.reference == null ? '' : ' · ${x.reference}'}',
                -x.amountXaf,
              ),
            _Line(
              folio.balanceXaf < 0 ? 'À rendre' : 'Reste à payer',
              folio.balanceXaf.abs(),
              bold: true,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (inHouse && folio.balanceXaf > 0)
                  FilledButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => DepositDialog(
                        reservation: r,
                        title: 'Encaisser',
                        initialAmountXaf: folio.balanceXaf,
                      ),
                    ),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Encaisser'),
                  ),
                if (inHouse)
                  FilledButton.tonalIcon(
                    onPressed: folio.canCheckOut
                        ? () => _checkOut(context, ref, folio)
                        : null,
                    icon: const Icon(Icons.logout),
                    label: const Text('Départ'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _print(context, ref, folio),
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Imprimer la note'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _checkOut(
    BuildContext context,
    WidgetRef ref,
    Folio folio,
  ) async {
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (repo) => repo.checkOut(folio.reservation.id),
      success:
          'Départ enregistré : chambre ${folio.reservation.roomNumber} '
          'libérée.',
    );
    if (ok) navigator.pop();
  }

  void _print(BuildContext context, WidgetRef ref, Folio folio) {
    final profile = ref.read(businessProfileProvider).value;
    showDialog<void>(
      context: context,
      builder: (_) => PrintablePreviewDialog(
        document: FolioPrintable.of(
          folio,
          header: [
            profile?.tradeName ?? profile?.legalName ?? 'Gestia Hôtel',
            if (profile != null) '${profile.address}, ${profile.city}',
          ],
        ),
        fileName: 'note-${folio.reservation.reference}',
        author: profile?.legalName ?? 'Gestia',
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.amount, {this.bold = false});

  final String label;
  final int amount;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontWeight: bold ? FontWeight.w700 : null);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(formatXaf(amount), style: style),
        ],
      ),
    );
  }
}
