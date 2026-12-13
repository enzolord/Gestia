import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/domain/stay_period.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Création ou modification d'une réservation : client, chambre, arrivée
/// et nombre de nuits, tarif (celui du type par défaut).
class ReservationDialog extends ConsumerStatefulWidget {
  const ReservationDialog({
    this.reservation,
    this.roomId,
    this.arrival,
    super.key,
  });

  /// Réservation à modifier ; `null` pour en créer une.
  final Reservation? reservation;

  /// Chambre et arrivée proposées (case libre touchée sur le planning).
  final String? roomId;
  final DateTime? arrival;

  @override
  ConsumerState<ReservationDialog> createState() => _ReservationDialogState();
}

class _ReservationDialogState extends ConsumerState<ReservationDialog> {
  late final Reservation? _existing = widget.reservation;
  late final _name = TextEditingController(text: _existing?.guestName);
  late final _phone = TextEditingController(text: _existing?.guestPhone);
  late final _nights = TextEditingController(
    text: '${_existing?.stay.nights ?? 1}',
  );
  late final _adults = TextEditingController(text: '${_existing?.adults ?? 1}');
  late final _children = TextEditingController(
    text: '${_existing?.children ?? 0}',
  );
  late final _rate = TextEditingController(
    text: _existing?.nightlyRateXaf.toString(),
  );
  late final _notes = TextEditingController(text: _existing?.notes);
  late String? _roomId = _existing?.roomId ?? widget.roomId;
  late ReservationSource _source = _existing?.source ?? ReservationSource.phone;
  late DateTime _arrival =
      _existing?.stay.arrival ??
      StayPeriod.day(widget.arrival ?? ref.read(clockProvider).now().toLocal());

  @override
  void dispose() {
    for (final c in [_name, _phone, _nights, _adults, _children, _rate]) {
      c.dispose();
    }
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickArrival() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _arrival,
      firstDate: _arrival.subtract(const Duration(days: 30)),
      lastDate: _arrival.add(const Duration(days: 730)),
    );
    if (picked != null) setState(() => _arrival = StayPeriod.day(picked));
  }

  Future<void> _save() async {
    final nights = parseInt(_nights.text);
    final adults = parseInt(_adults.text);
    final children = parseInt(_children.text) ?? 0;
    final roomId = _roomId;
    final messenger = ScaffoldMessenger.of(context);
    String? error;
    if (roomId == null) error = 'Choisissez une chambre.';
    if (nights == null || nights < 1) error = 'Au moins une nuit.';
    if (adults == null) error = 'Indiquez le nombre d’adultes.';
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    final draft = ReservationDraft(
      roomId: roomId!,
      guestName: _name.text,
      guestPhone: _phone.text,
      stay: StayPeriod(_arrival, _arrival.add(Duration(days: nights!))),
      adults: adults!,
      children: children,
      source: _source,
      nightlyRateXaf: parseInt(_rate.text),
      notes: _notes.text,
    );
    final navigator = Navigator.of(context);
    final existing = _existing;
    final ok = await runHotelAction(
      context,
      ref,
      (r) => existing == null
          ? r.createReservation(draft)
          : r.updateReservation(existing.id, draft),
      success: existing == null ? 'Réservation enregistrée.' : null,
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final rooms = ref.watch(roomsProvider).value ?? const <Room>[];
    final room = rooms.where((r) => r.id == _roomId).firstOrNull;
    final nights = parseInt(_nights.text) ?? 0;
    final rate = parseInt(_rate.text) ?? room?.roomType.nightlyRateXaf ?? 0;
    return AlertDialog(
      title: Text(
        _existing == null
            ? 'Nouvelle réservation'
            : 'Réservation ${_existing.reference}',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: _existing == null,
                decoration: const InputDecoration(labelText: 'Nom du client'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Téléphone (facultatif)',
                  hintText: '6 99 12 34 56',
                  helperText: 'Relie la réservation à la fiche client.',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _roomId,
                decoration: const InputDecoration(labelText: 'Chambre'),
                items: [
                  for (final r in rooms)
                    DropdownMenuItem(
                      value: r.id,
                      child: Text('${r.number} · ${r.roomType.name}'),
                    ),
                ],
                onChanged: (v) => setState(() => _roomId = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickArrival,
                      icon: const Icon(Icons.event),
                      label: Text('Arrivée ${formatDay(_arrival)}'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _nights,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Nuits'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _adults,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Adultes'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _children,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Enfants'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ReservationSource>(
                initialValue: _source,
                decoration: const InputDecoration(labelText: 'Canal'),
                items: [
                  for (final s in ReservationSource.values)
                    DropdownMenuItem(value: s, child: Text(s.label)),
                ],
                onChanged: (v) => setState(() => _source = v ?? _source),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _rate,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Tarif par nuit',
                  suffixText: 'FCFA',
                  hintText: room == null
                      ? null
                      : formatXaf(
                          room.roomType.nightlyRateXaf,
                          withCurrency: false,
                        ),
                  helperText: 'Vide = tarif du type de chambre.',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(
                  labelText: 'Remarques (facultatif)',
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Hébergement : ${formatXaf(rate * nights)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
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
