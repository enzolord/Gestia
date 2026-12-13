import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Choix du membre du personnel qui autorise une action sensible, parmi
/// [candidates]. Sans aucun candidat, propose de créer le compte du
/// propriétaire (en attendant le module Personnel).
class ResponsiblePicker extends ConsumerStatefulWidget {
  const ResponsiblePicker({
    required this.candidates,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final List<StaffMemberRow> candidates;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  ConsumerState<ResponsiblePicker> createState() => _ResponsiblePickerState();
}

class _ResponsiblePickerState extends ConsumerState<ResponsiblePicker> {
  final _ownerName = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ownerName.dispose();
    super.dispose();
  }

  Future<void> _createOwner() async {
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final owner = await directory.createOwner(_ownerName.text);
      widget.onChanged(owner.id);
    } on AuthorizationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.candidates.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Aucun responsable enregistré.'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('owner-name'),
                  controller: _ownerName,
                  decoration: InputDecoration(
                    labelText: 'Nom du propriétaire',
                    errorText: _error,
                  ),
                ),
              ),
              TextButton(
                key: const Key('owner-create'),
                onPressed: _createOwner,
                child: const Text('Créer'),
              ),
            ],
          ),
        ],
      );
    }
    final selected = widget.candidates.any((s) => s.id == widget.value)
        ? widget.value
        : null;
    return DropdownButtonFormField<String>(
      key: const Key('responsible'),
      initialValue: selected,
      decoration: const InputDecoration(labelText: 'Autorisé par'),
      items: [
        for (final s in widget.candidates)
          DropdownMenuItem(
            value: s.id,
            child: Text('${s.displayName} (${s.role.label})'),
          ),
      ],
      onChanged: widget.onChanged,
    );
  }
}
