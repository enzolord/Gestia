import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';
import 'package:gestia/features/staff/presentation/staff_lock_screen.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:material_ui/material_ui.dart';

/// Gestion du personnel : comptes, rôles, codes PIN, activation, et
/// récapitulatif des droits de chaque rôle. Réservé aux responsables.
class StaffPage extends ConsumerStatefulWidget {
  const StaffPage({super.key});

  static const path = '/personnel';

  @override
  ConsumerState<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends ConsumerState<StaffPage> {
  final _search = TextEditingController();
  StaffRole? _roleFilter;
  bool _showInactive = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(currentStaffProvider);
    if (!actor.can(StaffPermissions.manageStaff)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Personnel')),
        body: const Center(
          child: Text('Réservé au propriétaire et aux gérants.'),
        ),
      );
    }
    final manageable = StaffPermissions.manageableBy(actor!.role);
    final staff = ref.watch(allStaffProvider).value ?? const [];
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final s in staff)
        if ((_showInactive || s.isActive) &&
            (_roleFilter == null || s.role == _roleFilter) &&
            (query.isEmpty || s.displayName.toLowerCase().contains(query)))
          s,
    ];
    final activeCount = staff.where((s) => s.isActive).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Personnel')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('staff-add'),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => StaffFormDialog(actor: actor),
        ),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Ajouter'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Text(
                '$activeCount compte${activeCount > 1 ? 's' : ''} actif'
                '${activeCount > 1 ? 's' : ''}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('staff-search'),
                controller: _search,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Rechercher un nom',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    label: const Text('Tous'),
                    selected: _roleFilter == null,
                    onSelected: (_) => setState(() => _roleFilter = null),
                  ),
                  for (final role in StaffRole.values)
                    ChoiceChip(
                      label: Text(role.label),
                      selected: _roleFilter == role,
                      onSelected: (_) => setState(() => _roleFilter = role),
                    ),
                  FilterChip(
                    key: const Key('staff-show-inactive'),
                    label: const Text('Comptes désactivés'),
                    selected: _showInactive,
                    onSelected: (v) => setState(() => _showInactive = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Aucun membre.')),
                ),
              for (final s in shown)
                _StaffTile(
                  staff: s,
                  isMe: s.id == actor.id,
                  canManage: manageable.contains(s.role),
                ),
              const SizedBox(height: 24),
              const _RightsOverview(),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffTile extends ConsumerWidget {
  const _StaffTile({
    required this.staff,
    required this.isMe,
    required this.canManage,
  });

  final StaffMemberRow staff;
  final bool isMe;
  final bool canManage;

  Future<void> _run(
    BuildContext context,
    Future<void> Function(String actorId) action,
    String done,
    WidgetRef ref,
  ) async {
    final actor = ref.read(currentStaffProvider);
    if (actor == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(actor.id);
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on AuthorizationException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasPin = PinHasher.hasPin(staff.pinHash);
    final scheme = Theme.of(context).colorScheme;
    final status = [
      staff.role.label,
      if (!staff.isActive) 'désactivé',
      if (hasPin) 'PIN défini' else 'sans PIN (ne se connecte pas)',
    ].join(' · ');
    return Card(
      child: ListTile(
        key: Key('staff-${staff.id}'),
        leading: CircleAvatar(
          backgroundColor: staff.isActive ? null : scheme.surfaceContainerHigh,
          child: Text(initials(staff.displayName)),
        ),
        title: Text(isMe ? '${staff.displayName} (vous)' : staff.displayName),
        subtitle: Text(status),
        enabled: staff.isActive || canManage,
        trailing: !canManage
            ? null
            : PopupMenuButton<String>(
                key: Key('staff-actions-${staff.id}'),
                tooltip: 'Actions',
                onSelected: (value) async {
                  final actor = ref.read(currentStaffProvider)!;
                  final directory = await ref.read(
                    staffDirectoryProvider.future,
                  );
                  if (!context.mounted) return;
                  switch (value) {
                    case 'edit':
                      await showDialog<void>(
                        context: context,
                        builder: (_) =>
                            StaffFormDialog(actor: actor, existing: staff),
                      );
                    case 'pin':
                      final pin = await showDialog<String>(
                        context: context,
                        builder: (_) => NewPinDialog(name: staff.displayName),
                      );
                      if (pin == null || !context.mounted) return;
                      await _run(
                        context,
                        (id) => directory.setPin(staff.id, pin, actorId: id),
                        'Code PIN de ${staff.displayName} enregistré.',
                        ref,
                      );
                    case 'toggle':
                      await _run(
                        context,
                        (id) => directory.setActive(
                          staff.id,
                          active: !staff.isActive,
                          actorId: id,
                        ),
                        staff.isActive
                            ? '${staff.displayName} est désactivé.'
                            : '${staff.displayName} est réactivé.',
                        ref,
                      );
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    key: Key('staff-edit'),
                    value: 'edit',
                    child: Text('Modifier le nom ou le rôle'),
                  ),
                  PopupMenuItem(
                    key: const Key('staff-pin'),
                    value: 'pin',
                    child: Text(
                      hasPin ? 'Réinitialiser le code PIN' : 'Définir un PIN',
                    ),
                  ),
                  if (!isMe && staff.role != StaffRole.owner)
                    PopupMenuItem(
                      key: const Key('staff-toggle'),
                      value: 'toggle',
                      child: Text(staff.isActive ? 'Désactiver' : 'Réactiver'),
                    ),
                ],
              ),
      ),
    );
  }
}

/// Tableau des rôles : ce que chacun voit et peut faire.
class _RightsOverview extends StatelessWidget {
  const _RightsOverview();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Rôles et droits', style: text.titleMedium),
            const SizedBox(height: 8),
            for (final role in StaffRole.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${role.label} : ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(text: role.description),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 16,
                columns: [
                  const DataColumn(label: Text('Action sensible')),
                  for (final role in StaffRole.values)
                    DataColumn(label: Text(role.label)),
                ],
                rows: [
                  for (final (label, roles) in StaffPermissions.overview)
                    DataRow(
                      cells: [
                        DataCell(Text(label)),
                        for (final role in StaffRole.values)
                          DataCell(
                            Icon(
                              roles.contains(role)
                                  ? Icons.check_circle
                                  : Icons.remove,
                              size: 18,
                              semanticLabel: roles.contains(role)
                                  ? 'autorisé'
                                  : 'non autorisé',
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ajout ou modification d'un membre. À la création, le PIN est facultatif
/// (un compte sans PIN ne se connecte pas mais peut recevoir des tâches).
class StaffFormDialog extends ConsumerStatefulWidget {
  const StaffFormDialog({required this.actor, this.existing, super.key});

  final StaffMemberRow actor;
  final StaffMemberRow? existing;

  @override
  ConsumerState<StaffFormDialog> createState() => _StaffFormDialogState();
}

class _StaffFormDialogState extends ConsumerState<StaffFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.displayName);
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  late StaffRole _role;
  String? _error;
  bool _busy = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final roles = _roles;
    _role =
        widget.existing?.role ??
        (roles.contains(StaffRole.cashier) ? StaffRole.cashier : roles.first);
  }

  List<StaffRole> get _roles {
    final allowed = StaffPermissions.manageableBy(widget.actor.role);
    return [
      for (final r in StaffRole.values)
        if (allowed.contains(r) || r == widget.existing?.role) r,
    ];
  }

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final existing = widget.existing;
      if (existing == null) {
        await directory.createMember(
          _name.text,
          _role,
          pin: _pin.text.isEmpty ? null : _pin.text,
          actorId: widget.actor.id,
        );
      } else {
        await directory.updateMember(
          existing.id,
          actorId: widget.actor.id,
          displayName: _name.text,
          role: _role,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on AuthorizationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSelf = widget.existing?.id == widget.actor.id;
    return AlertDialog(
      title: Text(_editing ? 'Modifier le membre' : 'Nouveau membre'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  key: const Key('staff-name'),
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Nom'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Indiquez le nom.' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<StaffRole>(
                  key: const Key('staff-role'),
                  initialValue: _role,
                  decoration: const InputDecoration(labelText: 'Rôle'),
                  items: [
                    for (final r in _roles)
                      DropdownMenuItem(value: r, child: Text(r.label)),
                  ],
                  onChanged: isSelf
                      ? null
                      : (r) => setState(() => _role = r ?? _role),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _role.description,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (!_editing) ...[
                  const SizedBox(height: 12),
                  PinField(
                    fieldKey: const Key('staff-pin-field'),
                    controller: _pin,
                    label: 'Code PIN (facultatif)',
                    optional: true,
                  ),
                  PinField(
                    fieldKey: const Key('staff-pin-confirm'),
                    controller: _confirm,
                    label: 'Confirmez le code PIN',
                    optional: true,
                    validator: (v) => v != _pin.text
                        ? 'Les deux codes sont différents.'
                        : null,
                  ),
                  Text(
                    'Sans code PIN, le membre ne peut pas se connecter.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      key: const Key('staff-form-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('staff-save'),
          onPressed: _busy ? null : _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Saisie d'un nouveau PIN avec confirmation. Renvoie le PIN.
class NewPinDialog extends StatefulWidget {
  const NewPinDialog({required this.name, super.key});

  final String name;

  @override
  State<NewPinDialog> createState() => _NewPinDialogState();
}

class _NewPinDialogState extends State<NewPinDialog> {
  final _formKey = GlobalKey<FormState>();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Code PIN de ${widget.name}'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PinField(
                fieldKey: const Key('new-pin'),
                controller: _pin,
                label: 'Nouveau code PIN',
              ),
              PinField(
                fieldKey: const Key('new-pin-confirm'),
                controller: _confirm,
                label: 'Confirmez le code PIN',
                validator: (v) =>
                    v != _pin.text ? 'Les deux codes sont différents.' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('new-pin-save'),
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(_pin.text);
            }
          },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
