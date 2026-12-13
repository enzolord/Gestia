import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/domain/saspay_config.dart';
import 'package:gestia/features/payments/presentation/payment_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Réglages SasPay de cet appareil : clé secrète, e-mail de contact et
/// prise en charge de la commission. La clé reste dans le coffre sécurisé
/// de l'appareil ; elle n'est ni synchronisée ni affichée en clair.
class SasPaySettingsPage extends ConsumerStatefulWidget {
  const SasPaySettingsPage({super.key});

  static const path = '/reseau/mobile-money';

  @override
  ConsumerState<SasPaySettingsPage> createState() => _SasPaySettingsPageState();
}

class _SasPaySettingsPageState extends ConsumerState<SasPaySettingsPage> {
  final _formKey = GlobalKey<FormState>();
  final _key = TextEditingController();
  final _email = TextEditingController();
  SasPayFeeMode? _feeMode;

  @override
  void dispose() {
    _key.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _save(SasPayConfig? current) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final key = _key.text.trim();
    await ref
        .read(sasPayConfigProvider.notifier)
        .save(
          SasPayConfig(
            // Champ vide : on garde la clé déjà enregistrée.
            secretKey: key.isEmpty ? current!.secretKey : key,
            contactEmail: _email.text.trim(),
            feeMode: _feeMode ?? SasPayFeeMode.deducted,
          ),
        );
    _key.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Réglages SasPay enregistrés.')),
    );
  }

  Future<void> _clear() async {
    await ref.read(sasPayConfigProvider.notifier).clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Clé supprimée : mode démonstration.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(sasPayConfigProvider);
    if (async.isLoading && !async.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final current = async.value;
    final channel =
        ref.watch(mobileMoneyChannelProvider).value ?? MobileMoneyChannel.demo;
    if (_feeMode == null) {
      _feeMode = current?.feeMode ?? SasPayFeeMode.deducted;
      _email.text = current?.contactEmail ?? '';
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Paiements Mobile Money')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Mode d’encaissement de cet appareil',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                RadioGroup<MobileMoneyChannel>(
                  groupValue: channel,
                  onChanged: (c) async {
                    if (c != null) {
                      await ref
                          .read(mobileMoneyChannelProvider.notifier)
                          .select(c);
                    }
                  },
                  child: Column(
                    children: [
                      for (final c in MobileMoneyChannel.values)
                        RadioListTile(
                          key: Key('momo-channel-${c.name}'),
                          value: c,
                          title: Text(c.label),
                          subtitle: Text(c.description),
                        ),
                    ],
                  ),
                ),
                if (channel == MobileMoneyChannel.sasPay) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: ListTile(
                      leading: Icon(
                        current == null ? Icons.science : Icons.verified_user,
                      ),
                      title: Text(
                        current == null
                            ? 'Pas encore de clé : mode démonstration'
                            : current.isLive
                            ? 'SasPay en production'
                            : 'SasPay en mode test',
                      ),
                      subtitle: Text(
                        current == null
                            ? 'Saisissez une clé SasPay pour encaisser.'
                            : 'Clé ${current.maskedKey}',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _key,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Clé secrète SasPay',
                      hintText: current == null
                          ? 'sk_live_…'
                          : 'Laisser vide pour garder la clé actuelle',
                      helperText:
                          'Tableau de bord SasPay › Développeurs. Préférez une '
                          'clé limitée aux encaissements (portée PAYIN).',
                    ),
                    validator: (value) {
                      final key = value?.trim() ?? '';
                      if (key.isEmpty && current != null) return null;
                      return SasPayConfig.validateKey(key);
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'E-mail du restaurant',
                      helperText:
                          'Envoyé à SasPay à la place de celui du client.',
                    ),
                    validator: (v) => SasPayConfig.validateEmail(v ?? ''),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Commission SasPay',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  RadioGroup<SasPayFeeMode>(
                    groupValue: _feeMode,
                    onChanged: (m) => setState(() => _feeMode = m),
                    child: Column(
                      children: [
                        for (final mode in SasPayFeeMode.values)
                          RadioListTile(value: mode, title: Text(mode.label)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () => _save(current),
                    icon: const Icon(Icons.save),
                    label: const Text('Enregistrer'),
                  ),
                  if (current != null) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _clear,
                      child: const Text('Supprimer la clé de cet appareil'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
