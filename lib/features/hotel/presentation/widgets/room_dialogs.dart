import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/presentation/hotel_actions.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Création ou modification d'un type de chambre (nom, tarif, capacité).
class RoomTypeDialog extends ConsumerStatefulWidget {
  const RoomTypeDialog({this.roomType, super.key});

  final RoomType? roomType;

  @override
  ConsumerState<RoomTypeDialog> createState() => _RoomTypeDialogState();
}

class _RoomTypeDialogState extends ConsumerState<RoomTypeDialog> {
  late final _name = TextEditingController(text: widget.roomType?.name);
  late final _rate = TextEditingController(
    text: widget.roomType?.nightlyRateXaf.toString(),
  );
  late final _capacity = TextEditingController(
    text: '${widget.roomType?.capacity ?? 2}',
  );
  late final _description = TextEditingController(
    text: widget.roomType?.description,
  );

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _capacity.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rate = parseInt(_rate.text);
    final capacity = parseInt(_capacity.text);
    final messenger = ScaffoldMessenger.of(context);
    if (rate == null || capacity == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Saisissez un tarif et une capacité.')),
      );
      return;
    }
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.saveRoomType(
        id: widget.roomType?.id,
        name: _name.text,
        nightlyRateXaf: rate,
        capacity: capacity,
        description: _description.text,
      ),
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.roomType == null ? 'Nouveau type de chambre' : 'Type de chambre',
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Nom',
                hintText: 'Standard, Suite, Climatisée…',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _rate,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Tarif par nuit',
                suffixText: 'FCFA',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _capacity,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Personnes au plus'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Description (facultatif)',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}

/// Création ou modification d'une chambre.
class RoomDialog extends ConsumerStatefulWidget {
  const RoomDialog({this.room, super.key});

  final Room? room;

  @override
  ConsumerState<RoomDialog> createState() => _RoomDialogState();
}

class _RoomDialogState extends ConsumerState<RoomDialog> {
  late final _number = TextEditingController(text: widget.room?.number);
  late final _floor = TextEditingController(text: widget.room?.floor);
  late final _notes = TextEditingController(text: widget.room?.notes);
  late String? _typeId = widget.room?.roomType.id;

  @override
  void dispose() {
    _number.dispose();
    _floor.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final typeId = _typeId;
    if (typeId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choisissez un type de chambre.')),
      );
      return;
    }
    final navigator = Navigator.of(context);
    final ok = await runHotelAction(
      context,
      ref,
      (r) => r.saveRoom(
        id: widget.room?.id,
        number: _number.text,
        roomTypeId: typeId,
        floor: _floor.text,
        notes: _notes.text,
      ),
    );
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final types = ref.watch(roomTypesProvider).value ?? const [];
    return AlertDialog(
      title: Text(widget.room == null ? 'Nouvelle chambre' : 'Chambre'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _number,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Numéro',
                hintText: '101',
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _typeId,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final t in types)
                  DropdownMenuItem(value: t.id, child: Text(t.name)),
              ],
              onChanged: (v) => setState(() => _typeId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _floor,
              decoration: const InputDecoration(
                labelText: 'Étage ou bâtiment (facultatif)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              decoration: const InputDecoration(
                labelText: 'Remarques (facultatif)',
                hintText: 'Vue piscine, lit double…',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(onPressed: _save, child: const Text('Enregistrer')),
      ],
    );
  }
}
