import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/pin_pad.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:material_ui/material_ui.dart';

/// Membre du personnel qui autorise une action sensible, parmi
/// [candidates] (les rôles autorisés).
///
/// Si le membre connecté en fait partie, il est retenu d'office. Sinon, un
/// responsable valide sur place avec son code PIN (« validation
/// responsable »). Personne ne peut être choisi sans s'être authentifié.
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
  /// Membres authentifiés par PIN dans ce formulaire.
  final _verified = <String>{};

  List<StaffMemberRow> get _withPin => [
    for (final s in widget.candidates)
      if (PinHasher.hasPin(s.pinHash)) s,
  ];

  Future<void> _authorize() async {
    final staff = await showDialog<StaffMemberRow>(
      context: context,
      builder: (_) => PinAuthorizationDialog(candidates: _withPin),
    );
    if (staff == null || !mounted) return;
    setState(() => _verified.add(staff.id));
    widget.onChanged(staff.id);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentStaffProvider);
    final meAllowed = me != null && widget.candidates.any((s) => s.id == me.id);
    if (meAllowed) _verified.add(me.id);
    final selected = widget.candidates
        .where((s) => s.id == widget.value && _verified.contains(s.id))
        .firstOrNull;
    if (selected == null && meAllowed) {
      // Le membre connecté autorise lui-même l'action.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.value != me.id) widget.onChanged(me.id);
      });
    }
    final shown = selected ?? (meAllowed ? me : null);
    if (_withPin.isEmpty && shown == null) {
      return const Text(
        'Aucun responsable autorisé n’a de code PIN. Ajoutez-en un dans '
        'Paramètres > Personnel.',
        key: Key('responsible-none'),
      );
    }
    return InputDecorator(
      decoration: const InputDecoration(labelText: 'Autorisé par'),
      child: Row(
        children: [
          Expanded(
            child: Text(
              shown == null
                  ? 'Validation par code PIN requise'
                  : '${shown.displayName} (${shown.role.label})',
              key: const Key('responsible'),
            ),
          ),
          TextButton.icon(
            key: const Key('responsible-pin'),
            onPressed: _withPin.isEmpty ? null : () => unawaited(_authorize()),
            icon: const Icon(Icons.pin_outlined, size: 18),
            label: Text(shown == null ? 'Valider' : 'Autre responsable'),
          ),
        ],
      ),
    );
  }
}

/// Validation d'une action par un responsable : choix du compte puis code
/// PIN. Renvoie le membre authentifié.
class PinAuthorizationDialog extends ConsumerStatefulWidget {
  const PinAuthorizationDialog({required this.candidates, super.key});

  final List<StaffMemberRow> candidates;

  @override
  ConsumerState<PinAuthorizationDialog> createState() =>
      _PinAuthorizationDialogState();
}

class _PinAuthorizationDialogState
    extends ConsumerState<PinAuthorizationDialog> {
  late String? _staffId = widget.candidates.length == 1
      ? widget.candidates.single.id
      : null;
  String? _error;
  bool _busy = false;

  Future<void> _submit(String pin) async {
    final id = _staffId;
    if (id == null) {
      setState(() => _error = 'Choisissez le responsable.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final staff = await directory.verifyPin(id, pin);
      if (mounted) Navigator.of(context).pop(staff);
    } on AuthorizationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Validation responsable'),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                key: const Key('authorize-staff'),
                initialValue: _staffId,
                decoration: const InputDecoration(labelText: 'Responsable'),
                items: [
                  for (final s in widget.candidates)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text('${s.displayName} (${s.role.label})'),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _staffId = v;
                  _error = null;
                }),
              ),
              const SizedBox(height: 16),
              PinPad(onSubmit: _submit, error: _error, busy: _busy),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}
