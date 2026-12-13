import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:gestia/features/hotel/presentation/widgets/check_in_dialog.dart';
import 'package:gestia/features/hotel/presentation/widgets/folio_sheet.dart';
import 'package:gestia/features/hotel/presentation/widgets/reservation_dialog.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:material_ui/material_ui.dart';

/// Détail d'une réservation : séjour, montants, acomptes et actions.
class ReservationSheet extends ConsumerWidget {
  const ReservationSheet({required this.reservation, super.key});

  final Reservation reservation;

  static Future<void> show(BuildContext context, Reservation r) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => ReservationSheet(reservation: r),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = reservation;
    final p = GestiaPalette.of(context);
    final payments =
        ref.watch(reservationPaymentsProvider(r.id)).value ?? const [];
    final paid = payments.fold(0, (sum, x) => sum + x.amountXaf);
    final balance = r.lodgingXaf - paid;
    final expected = r.status == ReservationStatus.confirmed;
    final inHouse = r.status == ReservationStatus.checkedIn;
    final arrived = !r.stay.arrival.isAfter(
      StayPeriod.day(ref.watch(clockProvider).now()),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${r.guestName} · chambre ${r.roomNumber}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              '${r.reference} · ${r.status.label} · ${r.source.label}',
              style: TextStyle(color: p.muted),
            ),
            const SizedBox(height: 12),
            Text(formatStay(r)),
            Text(
              '${r.adults} adulte(s)'
              '${r.children > 0 ? ', ${r.children} enfant(s)' : ''}'
              '${r.guestPhone == null ? '' : ' · ${r.guestPhone}'}',
            ),
            if (r.notes != null) Text(r.notes!),
            const Divider(height: 28),
            _AmountRow(
              'Hébergement (${formatXaf(r.nightlyRateXaf)} / nuit)',
              r.lodgingXaf,
            ),
            for (final x in payments)
              _AmountRow(
                'Acompte ${x.method.label}'
                '${x.reference == null ? '' : ' · ${x.reference}'}',
                -x.amountXaf,
              ),
            _AmountRow('Reste à payer', balance, bold: true),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (expected && arrived)
                  FilledButton.icon(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      final done = await showDialog<bool>(
                        context: context,
                        builder: (_) => CheckInDialog(reservation: r),
                      );
                      if (done ?? false) navigator.pop();
                    },
                    icon: const Icon(Icons.login),
                    label: const Text('Arrivée'),
                  ),
                if (inHouse || r.status == ReservationStatus.checkedOut)
                  FilledButton.icon(
                    onPressed: () => FolioSheet.show(context, r.id),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Note du séjour'),
                  ),
                if (expected)
                  OutlinedButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => DepositDialog(reservation: r),
                    ),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Acompte'),
                  ),
                if (expected || inHouse)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      showDialog<void>(
                        context: context,
                        builder: (_) => ReservationDialog(reservation: r),
                      );
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(inHouse ? 'Prolonger / écourter' : 'Modifier'),
                  ),
                if (expected) ...[
                  OutlinedButton(
                    onPressed: () async {
                      final navigator = Navigator.of(context);
                      final ok = await runHotelAction(
                        context,
                        ref,
                        (repo) => repo.markNoShow(r.id),
                        success: 'Client marqué non présenté.',
                      );
                      if (ok) navigator.pop();
                    },
                    child: const Text('Non présenté'),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: p.dangerFg),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => CancelReservationDialog(reservation: r),
                    ),
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Annuler la réservation'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow(this.label, this.amount, {this.bold = false});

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

/// Saisie d'un acompte (espèces, Mobile Money avec référence, carte).
class DepositDialog extends ConsumerStatefulWidget {
  const DepositDialog({
    required this.reservation,
    this.title = 'Acompte',
    this.initialAmountXaf,
    super.key,
  });

  final Reservation reservation;
  final String title;

  /// Montant proposé (solde de la note au départ).
  final int? initialAmountXaf;

  @override
  ConsumerState<DepositDialog> createState() => _DepositDialogState();
}

class _DepositDialogState extends ConsumerState<DepositDialog> {
  late final _amount = TextEditingController(
    text: widget.initialAmountXaf?.toString(),
  );
  final _reference = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;

  static const List<PaymentMethod> _methods = [
    PaymentMethod.cash,
    PaymentMethod.orangeMoney,
    PaymentMethod.mtnMobileMoney,
    PaymentMethod.card,
  ];

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = parseInt(_amount.text);
    if (amount == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Saisissez un montant.')));
      return;
    }
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.recordPayment(
        widget.reservation.id,
        method: _method,
        amountXaf: amount,
        reference: _reference.text,
      ),
      success: '${formatXaf(amount)} encaissés.',
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<PaymentMethod>(
              segments: [
                for (final m in _methods)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {_method},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _method = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Montant',
                suffixText: 'FCFA',
              ),
            ),
            if (_method != PaymentMethod.cash) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _reference,
                decoration: const InputDecoration(
                  labelText: 'Référence de la transaction',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}

/// Annulation avec motif obligatoire (inscrit au journal d'audit).
class CancelReservationDialog extends ConsumerStatefulWidget {
  const CancelReservationDialog({required this.reservation, super.key});

  final Reservation reservation;

  @override
  ConsumerState<CancelReservationDialog> createState() =>
      _CancelReservationDialogState();
}

class _CancelReservationDialogState
    extends ConsumerState<CancelReservationDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.cancelReservation(widget.reservation.id, reason: _reason.text),
      success: 'Réservation ${widget.reservation.reference} annulée.',
    );
    if (ok) {
      navigator
        ..pop()
        ..pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Annuler ${widget.reservation.reference} ?'),
      content: SizedBox(
        width: 360,
        child: TextField(
          controller: _reason,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Motif',
            helperText: 'Inscrit au journal d’audit.',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Retour'),
        ),
        FilledButton(onPressed: _confirm, child: const Text('Annuler')),
      ],
    );
  }
}
