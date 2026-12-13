import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping.dart';
import 'package:gestia/features/housekeeping/domain/housekeeping_enums.dart';
import 'package:gestia/features/housekeeping/presentation/housekeeping_providers.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';
import 'package:gestia/features/staff/presentation/responsible_picker.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Exécute une action de ménage et affiche l'erreur métier éventuelle.
Future<bool> runHousekeepingAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(HousekeepingRepository repository) action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final repository = await ref.read(housekeepingRepositoryProvider.future);
    await action(repository);
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } on HousekeepingException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } on AuthorizationException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
  return false;
}

/// Couleurs (fond, texte) d'un état de chambre.
(Color, Color) roomStatusColors(BuildContext context, RoomBoardEntry room) {
  final p = GestiaPalette.of(context);
  if (room.isAvailable) return (p.successBg, p.successFg);
  return switch (room.status) {
    RoomStatus.ready => (p.surface, p.ink),
    RoomStatus.dirty => (p.warningBg, p.warningFg),
    RoomStatus.cleaning => (p.canvas, p.brandStrong),
    RoomStatus.outOfService => (p.dangerBg, p.dangerFg),
  };
}

/// Ménage : tableau des chambres pour la réception et liste de tâches
/// pour les femmes de chambre (pensée pour le téléphone).
class HousekeepingTab extends StatefulWidget {
  const HousekeepingTab({super.key});

  @override
  State<HousekeepingTab> createState() => _HousekeepingTabState();
}

enum _View { tasks, board }

class _HousekeepingTabState extends State<HousekeepingTab> {
  _View _view = _View.tasks;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SegmentedButton<_View>(
            segments: const [
              ButtonSegment(
                value: _View.tasks,
                icon: Icon(Icons.checklist),
                label: Text('Mes tâches'),
              ),
              ButtonSegment(
                value: _View.board,
                icon: Icon(Icons.grid_view),
                label: Text('Chambres'),
              ),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
        ),
        Expanded(
          child: switch (_view) {
            _View.tasks => const HousekeeperTasksView(),
            _View.board => const RoomBoardView(),
          },
        ),
      ],
    );
  }
}

// --- Mes tâches ----------------------------------------------------------------

class HousekeeperTasksView extends ConsumerWidget {
  const HousekeeperTasksView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(housekeepersProvider).value ?? const [];
    final me = ref.watch(currentHousekeeperProvider);
    final meValid = staff.any((s) => s.id == me) ? me : null;
    final tasks =
        ref.watch(housekeepingTasksProvider(meValid)).value ??
        const <HousekeepingTask>[];
    final open = tasks.where((t) => t.status.isOpen).length;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    key: const Key('hk-me'),
                    initialValue: meValid,
                    decoration: const InputDecoration(labelText: 'Je suis'),
                    items: [
                      const DropdownMenuItem(child: Text('Toute l’équipe')),
                      for (final s in staff)
                        DropdownMenuItem(
                          value: s.id,
                          child: Text(s.displayName),
                        ),
                    ],
                    onChanged: (id) => ref
                        .read(currentHousekeeperProvider.notifier)
                        .select(id),
                  ),
                ),
                IconButton(
                  tooltip: 'Ajouter une personne au ménage',
                  icon: const Icon(Icons.person_add_alt),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const _NewHousekeeperDialog(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              open == 0
                  ? 'Aucune chambre à faire'
                  : '$open chambre${open > 1 ? 's' : ''} à faire',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (tasks.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: EmptyState(
                  icon: Icons.cleaning_services_outlined,
                  title: 'Pas de tâche aujourd’hui',
                  message:
                      'La réception prépare les tâches du jour depuis '
                      '« Chambres ».',
                ),
              ),
            for (final t in tasks) _TaskCard(task: t, me: meValid),
          ],
        ),
      ),
    );
  }
}

class _TaskCard extends ConsumerWidget {
  const _TaskCard({required this.task, required this.me});

  final HousekeepingTask task;
  final String? me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final t = task;
    final text = Theme.of(context).textTheme;
    final details = [
      t.kind.label,
      if (t.floor != null) t.floor!,
      t.assignedStaffName ?? 'Non attribuée',
    ].join(' · ');
    return Card(
      key: Key('hk-task-${t.roomNumber}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Chambre ${t.roomNumber}',
                    style: text.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(t.status.label, style: TextStyle(color: p.muted)),
                if (t.status.isOpen) _TaskMenu(task: t),
              ],
            ),
            if (t.arrivalToday && t.status.isOpen)
              Text(
                'Arrivée aujourd’hui : à faire en premier',
                style: TextStyle(color: p.warningFg),
              ),
            Text(details, style: TextStyle(color: p.muted)),
            if (t.notes != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(t.notes!),
              ),
            if (t.status.isOpen) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: t.status == HousekeepingTaskStatus.pending
                    ? FilledButton.icon(
                        key: Key('hk-start-${t.roomNumber}'),
                        onPressed: () => runHousekeepingAction(
                          context,
                          ref,
                          (r) => r.startTask(t.id, staffId: me),
                        ),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Commencer'),
                      )
                    : FilledButton.icon(
                        key: Key('hk-finish-${t.roomNumber}'),
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => _FinishTaskDialog(task: t),
                        ),
                        icon: const Icon(Icons.check),
                        label: const Text('Terminer : chambre prête'),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskMenu extends ConsumerWidget {
  const _TaskMenu({required this.task});

  final HousekeepingTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(housekeepersProvider).value ?? const [];
    return PopupMenuButton<String>(
      tooltip: 'Plus',
      onSelected: (value) async {
        if (value == '_cancel') {
          await runHousekeepingAction(
            context,
            ref,
            (r) => r.cancelTask(task.id),
            success: 'Tâche annulée.',
          );
        } else {
          await runHousekeepingAction(
            context,
            ref,
            (r) => r.assignTask(task.id, value == '_none' ? null : value),
          );
        }
      },
      itemBuilder: (_) => [
        for (final s in staff)
          PopupMenuItem(value: s.id, child: Text('Confier à ${s.displayName}')),
        const PopupMenuItem(
          value: '_none',
          child: Text('Retirer l’attribution'),
        ),
        const PopupMenuItem(value: '_cancel', child: Text('Annuler la tâche')),
      ],
    );
  }
}

class _FinishTaskDialog extends ConsumerStatefulWidget {
  const _FinishTaskDialog({required this.task});

  final HousekeepingTask task;

  @override
  ConsumerState<_FinishTaskDialog> createState() => _FinishTaskDialogState();
}

class _FinishTaskDialogState extends ConsumerState<_FinishTaskDialog> {
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Chambre ${widget.task.roomNumber} prête'),
      content: TextField(
        key: const Key('hk-finish-notes'),
        controller: _notes,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Remarque (facultatif)',
          hintText: 'Objet oublié, panne, linge manquant…',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('hk-finish-confirm'),
          onPressed: () async {
            final navigator = Navigator.of(context);
            final ok = await runHousekeepingAction(
              context,
              ref,
              (r) => r.finishTask(widget.task.id, notes: _notes.text),
              success: 'Chambre ${widget.task.roomNumber} prête.',
            );
            if (ok) navigator.pop();
          },
          child: const Text('Valider'),
        ),
      ],
    );
  }
}

class _NewHousekeeperDialog extends ConsumerStatefulWidget {
  const _NewHousekeeperDialog();

  @override
  ConsumerState<_NewHousekeeperDialog> createState() =>
      _NewHousekeeperDialogState();
}

class _NewHousekeeperDialogState extends ConsumerState<_NewHousekeeperDialog> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final row = await directory.createMember(
        _name.text,
        StaffRole.housekeeper,
      );
      ref.read(currentHousekeeperProvider.notifier).select(row.id);
      if (mounted) Navigator.of(context).pop();
    } on AuthorizationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Personne au ménage'),
      content: TextField(
        key: const Key('hk-new-name'),
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(labelText: 'Nom', errorText: _error),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('hk-new-save'),
          onPressed: _save,
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}

// --- Tableau des chambres --------------------------------------------------------

class RoomBoardView extends ConsumerWidget {
  const RoomBoardView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rooms =
        ref.watch(roomBoardProvider).value ?? const <RoomBoardEntry>[];
    final sorted = [...rooms]
      ..sort((a, b) => compareRoomNumbers(a.roomNumber, b.roomNumber));
    int count(bool Function(RoomBoardEntry) test) => rooms.where(test).length;
    final day = ref.watch(housekeepingDayProvider);
    if (rooms.isEmpty) {
      return const EmptyState(
        icon: Icons.bed_outlined,
        title: 'Aucune chambre',
        message: 'Ajoutez vos chambres dans l’onglet « Chambres ».',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Count('Libres', count((r) => r.isAvailable)),
            _Count(
              'Occupées',
              count((r) => r.occupancy == RoomOccupancy.occupied),
            ),
            _Count('Sales', count((r) => r.status == RoomStatus.dirty)),
            _Count(
              'En nettoyage',
              count((r) => r.status == RoomStatus.cleaning),
            ),
            _Count(
              'Hors service',
              count((r) => r.status == RoomStatus.outOfService),
            ),
            FilledButton.tonalIcon(
              key: const Key('hk-plan-day'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                var created = 0;
                final ok = await runHousekeepingAction(
                  context,
                  ref,
                  (r) async => created = await r.planDay(day),
                );
                if (ok) {
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        created == 0
                            ? 'Aucune nouvelle tâche : tout est déjà prévu.'
                            : '$created tâche${created > 1 ? 's' : ''} '
                                  'de ménage créée${created > 1 ? 's' : ''}.',
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.playlist_add_check),
              label: const Text('Préparer les tâches du jour'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final r in sorted) _RoomTile(room: r)],
        ),
      ],
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value);

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Chip(
    label: Text('$label : $value'),
    visualDensity: VisualDensity.compact,
  );
}

class _RoomTile extends ConsumerWidget {
  const _RoomTile({required this.room});

  final RoomBoardEntry room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (bg, fg) = roomStatusColors(context, room);
    final p = GestiaPalette.of(context);
    final flags = [
      if (room.occupancy == RoomOccupancy.occupied) 'Occupée',
      if (room.departureToday) 'Départ',
      if (room.arrivalToday) 'Arrivée',
    ];
    return SizedBox(
      width: 150,
      child: Card(
        key: Key('hk-room-${room.roomNumber}'),
        color: bg,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => _RoomActionsSheet(room: room),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.roomNumber,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: fg),
                ),
                Text(room.label, style: TextStyle(color: fg)),
                Text(
                  flags.isEmpty ? room.roomTypeName : flags.join(' · '),
                  style: TextStyle(color: p.muted, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoomActionsSheet extends ConsumerWidget {
  const _RoomActionsSheet({required this.room});

  final RoomBoardEntry room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(housekeepingDayProvider);
    final navigator = Navigator.of(context);
    Future<void> run(
      Future<void> Function(HousekeepingRepository r) action,
      String success,
    ) async {
      navigator.pop();
      await runHousekeepingAction(context, ref, action, success: success);
    }

    final oos = room.status == RoomStatus.outOfService;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text('Chambre ${room.roomNumber} · ${room.label}'),
            subtitle: Text(
              [
                room.roomTypeName,
                room.occupancy.label,
                if (room.statusReason != null) room.statusReason!,
              ].join(' · '),
            ),
          ),
          const Divider(height: 1),
          if (!oos) ...[
            for (final s in [RoomStatus.dirty, RoomStatus.ready])
              if (canChangeStatus(room.status, s))
                ListTile(
                  key: Key('hk-set-${s.name}'),
                  leading: Icon(
                    s == RoomStatus.ready
                        ? Icons.check_circle_outline
                        : Icons.cleaning_services_outlined,
                  ),
                  title: Text('Marquer « ${s.label.toLowerCase()} »'),
                  onTap: () => run(
                    (r) => r.setStatus(room.roomId, s),
                    'Chambre ${room.roomNumber} : ${s.label.toLowerCase()}.',
                  ),
                ),
            if (room.openTaskId == null)
              for (final kind in HousekeepingTaskKind.values)
                ListTile(
                  key: Key('hk-task-${kind.name}'),
                  leading: const Icon(Icons.add_task),
                  title: Text('Tâche : ${kind.label.toLowerCase()}'),
                  onTap: () => run(
                    (r) => r.createTask(room.roomId, day: day, kind: kind),
                    'Tâche ajoutée.',
                  ),
                ),
          ],
          ListTile(
            key: const Key('hk-oos'),
            leading: Icon(oos ? Icons.build_circle : Icons.block),
            title: Text(oos ? 'Remettre en service' : 'Mettre hors service'),
            onTap: () {
              navigator.pop();
              showDialog<void>(
                context: context,
                builder: (_) => OutOfServiceDialog(room: room),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Mise hors service (motif obligatoire) ou remise en service d'une
/// chambre, par un responsable. Inscrit au journal d'audit.
class OutOfServiceDialog extends ConsumerStatefulWidget {
  const OutOfServiceDialog({required this.room, super.key});

  final RoomBoardEntry room;

  @override
  ConsumerState<OutOfServiceDialog> createState() => _OutOfServiceDialogState();
}

class _OutOfServiceDialogState extends ConsumerState<OutOfServiceDialog> {
  final _reason = TextEditingController();
  String? _staffId;
  String? _error;
  bool _busy = false;

  bool get _returning => widget.room.status == RoomStatus.outOfService;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final staffId = _staffId;
    if (staffId == null) {
      setState(() => _error = 'Choisissez le responsable.');
      return;
    }
    setState(() => _busy = true);
    try {
      final repository = await ref.read(housekeepingRepositoryProvider.future);
      if (_returning) {
        await repository.returnToService(
          widget.room.roomId,
          staffId: staffId,
          day: ref.read(housekeepingDayProvider),
        );
      } else {
        await repository.setOutOfService(
          widget.room.roomId,
          reason: _reason.text,
          staffId: staffId,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } on HousekeepingException catch (e) {
      setState(() {
        _error = e.message;
        _busy = false;
      });
    } on AuthorizationException catch (e) {
      setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = ref.watch(roomOutOfServiceStaffProvider).value ?? const [];
    final error = _error;
    return AlertDialog(
      title: Text(
        _returning
            ? 'Remettre la chambre ${widget.room.roomNumber} en service'
            : 'Chambre ${widget.room.roomNumber} hors service',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ResponsiblePicker(
              candidates: staff,
              value: _staffId,
              onChanged: (id) => setState(() => _staffId = id),
            ),
            if (_returning)
              Text(
                'La chambre repasse « sale » et un grand ménage est '
                'ajouté aux tâches du jour.'
                '${widget.room.statusReason == null ? '' : '\nMotif : ${widget.room.statusReason}'}',
              )
            else
              TextField(
                key: const Key('hk-oos-reason'),
                controller: _reason,
                decoration: const InputDecoration(
                  labelText: 'Motif (obligatoire)',
                  hintText: 'Climatisation en panne, fuite d’eau…',
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error,
                  style: TextStyle(color: GestiaPalette.of(context).dangerFg),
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
        FilledButton(
          key: const Key('hk-oos-confirm'),
          onPressed: _busy ? null : _confirm,
          child: Text(
            _returning ? 'Remettre en service' : 'Mettre hors service',
          ),
        ),
      ],
    );
  }
}
