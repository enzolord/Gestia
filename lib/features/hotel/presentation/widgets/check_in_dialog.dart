import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/domain/hotel_enums.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Arrivée du client : fiche de police (registre des voyageurs).
class CheckInDialog extends ConsumerStatefulWidget {
  const CheckInDialog({required this.reservation, super.key});

  final Reservation reservation;

  @override
  ConsumerState<CheckInDialog> createState() => _CheckInDialogState();
}

class _CheckInDialogState extends ConsumerState<CheckInDialog> {
  late final _name = TextEditingController(text: widget.reservation.guestName);
  final _nationality = TextEditingController(text: 'Camerounaise');
  final _idNumber = TextEditingController();
  final _birthPlace = TextEditingController();
  final _profession = TextEditingController();
  final _residence = TextEditingController();
  final _comingFrom = TextEditingController();
  final _goingTo = TextEditingController();
  IdDocumentType _idType = IdDocumentType.nationalId;

  List<TextEditingController> get _controllers => [
    _name,
    _nationality,
    _idNumber,
    _birthPlace,
    _profession,
    _residence,
    _comingFrom,
    _goingTo,
  ];

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _confirm() async {
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.checkIn(
        widget.reservation.id,
        GuestRegistration(
          fullName: _name.text,
          nationality: _nationality.text,
          idDocumentType: _idType,
          idDocumentNumber: _idNumber.text,
          birthPlace: _birthPlace.text,
          profession: _profession.text,
          residence: _residence.text,
          comingFrom: _comingFrom.text,
          goingTo: _goingTo.text,
        ),
      ),
      success: 'Bienvenue : chambre ${widget.reservation.roomNumber} occupée.',
    );
    if (ok) navigator.pop(true);
  }

  Widget _field(TextEditingController c, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Arrivée · chambre ${widget.reservation.roomNumber}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Fiche de police'),
              ),
              _field(_name, 'Nom et prénoms'),
              _field(_nationality, 'Nationalité'),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<IdDocumentType>(
                  initialValue: _idType,
                  decoration: const InputDecoration(
                    labelText: 'Pièce d’identité',
                  ),
                  items: [
                    for (final t in IdDocumentType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) => setState(() => _idType = v ?? _idType),
                ),
              ),
              _field(_idNumber, 'Numéro de la pièce'),
              _field(_birthPlace, 'Lieu de naissance (facultatif)'),
              _field(_profession, 'Profession (facultatif)'),
              _field(_residence, 'Domicile habituel (facultatif)'),
              _field(_comingFrom, 'Venant de (facultatif)'),
              _field(_goingTo, 'Allant à (facultatif)'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('Valider l’arrivée'),
        ),
      ],
    );
  }
}
