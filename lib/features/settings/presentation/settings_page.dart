import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/ui/sync_status_indicator.dart';
import 'package:gestia/features/payments/presentation/saspay_settings_page.dart';
import 'package:gestia/features/settings/data/device_settings.dart';
import 'package:gestia/features/settings/presentation/settings_providers.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/staff_lock_screen.dart';
import 'package:gestia/features/staff/presentation/staff_page.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Paramètres : mon code PIN pour tous ; réglages de l'appareil (préfixe
/// des tickets, verrouillage automatique) et raccourcis pour les
/// responsables.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const path = '/parametres';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(currentStaffProvider);
    final admin = staff.can(StaffPermissions.settings);
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _Section('Mon compte'),
              Card(
                child: ListTile(
                  key: const Key('settings-my-pin'),
                  leading: const Icon(Icons.pin_outlined),
                  title: const Text('Changer mon code PIN'),
                  subtitle: Text(staff?.displayName ?? ''),
                  onTap: staff == null
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => const ChangeOwnPinDialog(),
                        ),
                ),
              ),
              if (admin) ...[
                const _Section('Cet appareil'),
                const _TicketPrefixCard(),
                const _AutoLockCard(),
                const _DeviceIdCard(),
                const _Section('Gestion'),
                Card(
                  child: Column(
                    children: [
                      if (staff.can(StaffPermissions.manageStaff))
                        ListTile(
                          key: const Key('settings-staff'),
                          leading: const Icon(Icons.badge_outlined),
                          title: const Text('Personnel, rôles et codes PIN'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(StaffPage.path),
                        ),
                      ListTile(
                        leading: const Icon(Icons.lan_outlined),
                        title: const Text('Réseau local et synchronisation'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            context.push(SyncStatusIndicator.networkPath),
                      ),
                      ListTile(
                        leading: const Icon(Icons.phone_android),
                        title: const Text('Paiements Mobile Money'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(SasPaySettingsPage.path),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _TicketPrefixCard extends ConsumerStatefulWidget {
  const _TicketPrefixCard();

  @override
  ConsumerState<_TicketPrefixCard> createState() => _TicketPrefixCardState();
}

class _TicketPrefixCardState extends ConsumerState<_TicketPrefixCard> {
  final _controller = TextEditingController();
  bool _loaded = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final actor = ref.read(currentStaffProvider);
    if (actor == null) return;
    final error = DeviceSettings.validatePrefix(_controller.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      final settings = await ref.read(deviceSettingsProvider.future);
      final value = await settings.setTicketPrefix(
        _controller.text,
        actorId: actor.id,
      );
      ref.invalidate(ticketPrefixProvider);
      _controller.text = value;
      setState(() => _error = null);
      messenger.showSnackBar(
        SnackBar(content: Text('Préfixe des tickets : $value.')),
      );
    } on AuthorizationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(ticketPrefixProvider).value;
    if (!_loaded && current != null) {
      _loaded = true;
      _controller.text = current;
    }
    final preview = current ?? 'C1';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Préfixe des tickets',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Chaque caisse doit avoir son propre préfixe pour que les '
              'numéros restent uniques hors ligne. Actuel : tickets '
              '$preview-0001, factures F$preview, avoirs A$preview, '
              'clôtures Z$preview. Un changement démarre de nouvelles '
              'séries ; les documents déjà émis restent intacts.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('settings-prefix'),
                    controller: _controller,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 4,
                    decoration: InputDecoration(
                      labelText: 'Préfixe (ex. C2, BAR)',
                      errorText: _error,
                    ),
                    onSubmitted: (_) => _save(),
                  ),
                ),
                const SizedBox(width: 12),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton(
                    key: const Key('settings-prefix-save'),
                    onPressed: _save,
                    child: const Text('Enregistrer'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoLockCard extends ConsumerWidget {
  const _AutoLockCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minutes = ref.watch(autoLockMinutesProvider).value ?? 0;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.lock_clock_outlined),
        title: const Text('Verrouillage automatique'),
        subtitle: const Text(
          'Après ce délai sans activité, le code PIN est redemandé.',
        ),
        trailing: DropdownButton<int>(
          key: const Key('settings-autolock'),
          value: minutes,
          items: [
            for (final m in DeviceSettings.autoLockChoices)
              DropdownMenuItem(
                value: m,
                child: Text(m == 0 ? 'Jamais' : '$m min'),
              ),
          ],
          onChanged: (m) async {
            final actor = ref.read(currentStaffProvider);
            if (m == null || actor == null) return;
            final settings = await ref.read(deviceSettingsProvider.future);
            await settings.setAutoLockMinutes(m, actorId: actor.id);
            ref.invalidate(autoLockMinutesProvider);
          },
        ),
      ),
    );
  }
}

class _DeviceIdCard extends ConsumerWidget {
  const _DeviceIdCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(deviceIdProvider).value ?? '…';
    return Card(
      child: ListTile(
        leading: const Icon(Icons.devices_outlined),
        title: const Text('Identifiant de l’appareil'),
        subtitle: SelectableText(id),
      ),
    );
  }
}

/// Changement de son propre PIN : l'ancien est vérifié d'abord.
class ChangeOwnPinDialog extends ConsumerStatefulWidget {
  const ChangeOwnPinDialog({super.key});

  @override
  ConsumerState<ChangeOwnPinDialog> createState() => _ChangeOwnPinDialogState();
}

class _ChangeOwnPinDialogState extends ConsumerState<ChangeOwnPinDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final me = ref.read(currentStaffProvider);
    if (me == null || !(_formKey.currentState?.validate() ?? false)) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      await directory.verifyPin(me.id, _current.text);
      await directory.setPin(me.id, _pin.text, actorId: me.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Votre code PIN est modifié.')),
      );
    } on AuthorizationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Changer mon code PIN'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('own-pin-current'),
                controller: _current,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Code actuel'),
              ),
              PinField(
                fieldKey: const Key('own-pin-new'),
                controller: _pin,
                label: 'Nouveau code PIN',
              ),
              PinField(
                fieldKey: const Key('own-pin-confirm'),
                controller: _confirm,
                label: 'Confirmez le code PIN',
                validator: (v) =>
                    v != _pin.text ? 'Les deux codes sont différents.' : null,
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          key: const Key('own-pin-save'),
          onPressed: _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
