import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/shell.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/pin_pad.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:material_ui/material_ui.dart';

/// Écran de verrouillage : choix du compte puis code PIN. Au premier
/// lancement, création du compte du propriétaire.
class StaffLockScreen extends ConsumerStatefulWidget {
  const StaffLockScreen({super.key});

  @override
  ConsumerState<StaffLockScreen> createState() => _StaffLockScreenState();
}

class _StaffLockScreenState extends ConsumerState<StaffLockScreen> {
  StaffMemberRow? _selected;
  String? _error;
  bool _busy = false;

  Future<void> _signIn(String pin) async {
    final staff = _selected;
    if (staff == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final row = await directory.verifyPin(staff.id, pin, signIn: true);
      ref.read(currentStaffProvider.notifier).signIn(row);
      if (mounted) setState(() => _selected = null);
    } on AuthorizationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edition = ref.watch(editionProvider);
    final accounts = ref.watch(signInAccountsProvider);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  GestiaLogo(size: 56, asset: edition.logoAsset),
                  const SizedBox(height: 8),
                  Text(
                    edition.displayName,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                  switch (accounts) {
                    AsyncData(value: final list) when list.isEmpty =>
                      const OwnerSetupForm(),
                    AsyncData(value: final list) => _buildSignIn(list),
                    AsyncError(:final error) => Text('Erreur : $error'),
                    _ => const CircularProgressIndicator(),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSignIn(List<StaffMemberRow> accounts) {
    final selected = _selected;
    if (selected == null) {
      return Column(
        children: [
          Text(
            'Qui êtes-vous ?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              for (final s in accounts)
                SizedBox(
                  width: 160,
                  child: Card(
                    child: InkWell(
                      key: Key('signin-${s.id}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() {
                        _selected = s;
                        _error = null;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            CircleAvatar(child: Text(initials(s.displayName))),
                            const SizedBox(height: 8),
                            Text(
                              s.displayName,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              s.role.label,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    }
    return Column(
      children: [
        ListTile(
          leading: CircleAvatar(child: Text(initials(selected.displayName))),
          title: Text(selected.displayName),
          subtitle: Text(selected.role.label),
          trailing: TextButton(
            key: const Key('signin-change'),
            onPressed: _busy
                ? null
                : () => setState(() {
                    _selected = null;
                    _error = null;
                  }),
            child: const Text('Changer'),
          ),
        ),
        const SizedBox(height: 8),
        PinPad(onSubmit: _signIn, error: _error, busy: _busy),
      ],
    );
  }
}

/// Initiales d'un nom pour les avatars.
String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  return parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
}

/// Création du compte du propriétaire et de son PIN au premier lancement.
class OwnerSetupForm extends ConsumerStatefulWidget {
  const OwnerSetupForm({super.key});

  @override
  ConsumerState<OwnerSetupForm> createState() => _OwnerSetupFormState();
}

class _OwnerSetupFormState extends ConsumerState<OwnerSetupForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final directory = await ref.read(staffDirectoryProvider.future);
      final owner = await directory.setupOwner(_name.text, _pin.text);
      ref.read(currentStaffProvider.notifier).signIn(owner);
    } on AuthorizationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Bienvenue ! Créez le compte du propriétaire.',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          const Text(
            'Il gère ensuite le personnel, les rôles et les codes PIN.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('owner-setup-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Votre nom'),
            textCapitalization: TextCapitalization.words,
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Indiquez votre nom.' : null,
          ),
          const SizedBox(height: 12),
          PinField(
            fieldKey: const Key('owner-setup-pin'),
            controller: _pin,
            label: 'Code PIN (4 à 6 chiffres)',
          ),
          const SizedBox(height: 12),
          PinField(
            fieldKey: const Key('owner-setup-confirm'),
            controller: _confirm,
            label: 'Confirmez le code PIN',
            validator: (v) =>
                v != _pin.text ? 'Les deux codes sont différents.' : null,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('owner-setup-submit'),
            onPressed: _busy ? null : _submit,
            child: const Text('Créer et se connecter'),
          ),
        ],
      ),
    );
  }
}

/// Champ de saisie d'un PIN masqué, validé par [PinPolicy].
class PinField extends StatelessWidget {
  const PinField({
    required this.controller,
    required this.label,
    this.fieldKey,
    this.validator,
    this.optional = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final Key? fieldKey;
  final FormFieldValidator<String>? validator;

  /// Champ vide accepté (PIN inchangé ou compte sans PIN).
  final bool optional;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      decoration: InputDecoration(labelText: label),
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: PinPolicy.maxLength,
      validator: (v) {
        final value = v ?? '';
        if (optional && value.isEmpty) return null;
        return PinPolicy.validate(value) ?? validator?.call(value);
      },
    );
  }
}
