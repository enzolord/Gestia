import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/customers/presentation/messaging_settings_page.dart';
import 'package:gestia/features/network/network_controller.dart';
import 'package:gestia/features/payments/presentation/saspay_settings_page.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Réglages du réseau local : rôle de l'appareil, code réseau, adresse de
/// secours, et état de la connexion.
class NetworkPage extends ConsumerStatefulWidget {
  const NetworkPage({super.key});

  @override
  ConsumerState<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends ConsumerState<NetworkPage> {
  final _formKey = GlobalKey<FormState>();
  final _key = TextEditingController();
  final _address = TextEditingController();
  NetworkRole? _role;

  @override
  void dispose() {
    _key.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await ref
        .read(networkControllerProvider.notifier)
        .configure(
          NetworkConfig(
            role: _role!,
            networkKey: _key.text.trim(),
            manualAddress: _address.text.trim(),
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Réglages enregistrés.')));
  }

  @override
  Widget build(BuildContext context) {
    final network = ref.watch(networkControllerProvider);
    if (_role == null) {
      // Premier affichage : on reprend la configuration enregistrée.
      _role = network.config.role;
      _key.text = network.config.networkKey;
      _address.text = network.config.manualAddress;
    }
    final role = _role!;
    return Scaffold(
      appBar: AppBar(title: const Text('Réseau local')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _StatusCard(state: network),
                const SizedBox(height: 24),
                Text(
                  'Rôle de cet appareil',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                RadioGroup<NetworkRole>(
                  groupValue: role,
                  onChanged: (r) => setState(() => _role = r),
                  child: const Column(
                    children: [
                      RadioListTile(
                        value: NetworkRole.off,
                        title: Text('Hors ligne'),
                        subtitle: Text('Les ventes restent sur cet appareil.'),
                      ),
                      RadioListTile(
                        value: NetworkRole.server,
                        title: Text('Caisse principale (serveur)'),
                        subtitle: Text(
                          'Le PC de caisse : les autres appareils s’y '
                          'connectent.',
                        ),
                      ),
                      RadioListTile(
                        value: NetworkRole.client,
                        title: Text('Appareil connecté'),
                        subtitle: Text(
                          'Tablette de salle, écran cuisine ou caisse '
                          'secondaire.',
                        ),
                      ),
                    ],
                  ),
                ),
                if (role != NetworkRole.off) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _key,
                    decoration: const InputDecoration(
                      labelText: 'Code réseau du restaurant',
                      helperText:
                          'Le même code sur tous les appareils. Il empêche '
                          'un appareil inconnu de se connecter.',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v ?? '').trim().length < NetworkConfig.minKeyLength
                        ? 'Au moins ${NetworkConfig.minKeyLength} caractères.'
                        : null,
                  ),
                ],
                if (role == NetworkRole.client) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _address,
                    decoration: const InputDecoration(
                      labelText: 'Adresse de la caisse (facultatif)',
                      hintText: '192.168.1.10',
                      helperText:
                          'À remplir seulement si la caisse n’est pas '
                          'trouvée automatiquement.',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final value = (v ?? '').trim();
                      if (value.isEmpty) return null;
                      return NetworkConfig(manualAddress: value).manualTarget ==
                              null
                          ? 'Adresse invalide (ex. 192.168.1.10:47600).'
                          : null;
                    },
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Enregistrer et appliquer'),
                ),
                const SizedBox(height: 24),
                ListTile(
                  leading: const Icon(Icons.phone_android),
                  title: const Text('Paiements Mobile Money'),
                  subtitle: const Text('Démonstration, manuel ou SasPay'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(SasPaySettingsPage.path),
                ),
                ListTile(
                  leading: const Icon(Icons.sms_outlined),
                  title: const Text('SMS et WhatsApp clients'),
                  subtitle: const Text('Démonstration, Orange SMS ou Twilio'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(MessagingSettingsPage.path),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state});

  final NetworkState state;

  @override
  Widget build(BuildContext context) {
    final (icon, title) = switch (state.phase) {
      NetworkPhase.off => (Icons.cloud_off, 'Hors ligne'),
      NetworkPhase.unsupported => (Icons.block, 'Non disponible ici'),
      NetworkPhase.starting => (Icons.hourglass_top, 'Démarrage…'),
      NetworkPhase.serving => (Icons.router, 'Caisse serveur active'),
      NetworkPhase.searching => (Icons.wifi_find, 'Recherche de la caisse…'),
      NetworkPhase.connecting => (Icons.sync, 'Connexion…'),
      NetworkPhase.connected => (Icons.wifi, 'Connecté à la caisse'),
      NetworkPhase.rejected => (Icons.gpp_bad, 'Connexion refusée'),
      NetworkPhase.error => (Icons.error_outline, 'Erreur'),
    };
    final lastSync = state.lastSyncAt?.toLocal();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 8),
                Text(title, style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            if (state.message != null) ...[
              const SizedBox(height: 8),
              Text(state.message!),
            ],
            if (state.serverAddress != null &&
                state.phase != NetworkPhase.serving) ...[
              const SizedBox(height: 4),
              Text('Caisse : ${state.serverAddress}'),
            ],
            if (lastSync != null) ...[
              const SizedBox(height: 4),
              Text(
                'Dernière synchro : '
                '${lastSync.hour.toString().padLeft(2, '0')}:'
                '${lastSync.minute.toString().padLeft(2, '0')}:'
                '${lastSync.second.toString().padLeft(2, '0')}',
              ),
            ],
            if (state.phase == NetworkPhase.serving) ...[
              const SizedBox(height: 8),
              if (state.peers.isEmpty)
                const Text('Aucun appareil connecté pour l’instant.')
              else
                for (final p in state.peers)
                  Text(
                    '• ${p.address} (version ${p.appVersion.isEmpty ? '?' : p.appVersion})',
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
