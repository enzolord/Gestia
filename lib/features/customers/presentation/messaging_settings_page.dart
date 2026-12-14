import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/customers/data/orange_sms_provider.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Réglages SMS / WhatsApp de cet appareil : fournisseur, identifiants,
/// message d'essai et file d'attente. Les identifiants restent dans le
/// coffre sécurisé de l'appareil ; ils ne sont ni synchronisés ni
/// réaffichés en clair.
class MessagingSettingsPage extends ConsumerWidget {
  const MessagingSettingsPage({super.key});

  static const path = '/reseau/messagerie';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backend = ref.watch(messagingBackendProvider);
    if (backend.isLoading && !backend.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final chosen = backend.value ?? MessagingBackend.demo;
    final effective = ref.watch(effectiveMessagingBackendProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('SMS et WhatsApp')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _QueueCard(),
              const SizedBox(height: 16),
              Text(
                'Fournisseur de cet appareil',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              RadioGroup<MessagingBackend>(
                groupValue: chosen,
                onChanged: (b) async {
                  if (b != null) {
                    await ref.read(messagingBackendProvider.notifier).select(b);
                  }
                },
                child: Column(
                  children: [
                    for (final b in MessagingBackend.values)
                      RadioListTile(
                        key: Key('messaging-backend-${b.name}'),
                        value: b,
                        title: Text(b.label),
                        subtitle: Text(b.description),
                      ),
                  ],
                ),
              ),
              if (chosen != effective)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.science),
                    title: Text('Identifiants manquants : mode démonstration'),
                    subtitle: Text(
                      'Aucun message ne part tant que les identifiants ne '
                      'sont pas enregistrés.',
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              switch (chosen) {
                MessagingBackend.demo => const SizedBox.shrink(),
                MessagingBackend.orange => const _OrangeForm(),
                MessagingBackend.twilio => const _TwilioForm(),
              },
              if (effective != MessagingBackend.demo) ...[
                const Divider(height: 32),
                const _TestMessage(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// État de la file : en attente, en échec, relance.
class _QueueCard extends ConsumerWidget {
  const _QueueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingMessagesProvider).value ?? 0;
    final failed = ref.watch(failedMessagesProvider).value ?? 0;
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.schedule_send),
            title: Text('$pending en attente · $failed en échec'),
            subtitle: const Text(
              'Les messages en attente partent automatiquement toutes les '
              'deux minutes dès que le réseau revient.',
            ),
          ),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            children: [
              if (failed > 0)
                TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final outbox = await ref.read(messageOutboxProvider.future);
                    final n = await outbox.retryAllFailed();
                    final report = await dispatchMessages(ref);
                    messenger.showSnackBar(
                      SnackBar(content: Text(_reportText(report, n))),
                    );
                  },
                  child: const Text('Relancer les échecs'),
                ),
              if (pending > 0)
                TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final report = await dispatchMessages(ref);
                    messenger.showSnackBar(
                      SnackBar(content: Text(_reportText(report, pending))),
                    );
                  },
                  child: const Text('Envoyer maintenant'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String _reportText(DispatchReport r, int total) =>
      '${r.sent} envoyé(s), ${r.failed} en échec, '
      '${r.remaining} toujours en attente (sur $total).';
}

class _OrangeForm extends ConsumerStatefulWidget {
  const _OrangeForm();

  @override
  ConsumerState<_OrangeForm> createState() => _OrangeFormState();
}

class _OrangeFormState extends ConsumerState<_OrangeForm> {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _secret = TextEditingController();
  final _sender = TextEditingController();
  final _name = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    for (final c in [_id, _secret, _sender, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(OrangeSmsConfig? current) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final secret = _secret.text.trim();
    await ref
        .read(orangeSmsConfigProvider.notifier)
        .save(
          OrangeSmsConfig(
            clientId: _id.text.trim(),
            // Champ vide : on garde le secret déjà enregistré.
            clientSecret: secret.isEmpty ? current!.clientSecret : secret,
            senderNumber: _sender.text.trim(),
            senderName: _name.text.trim(),
          ),
        );
    _secret.clear();
    _snack('Identifiants Orange enregistrés.');
  }

  Future<void> _checkCredit(OrangeSmsConfig config) async {
    try {
      final units = await OrangeSmsProvider(config: config).remainingUnits();
      _snack(
        units == null
            ? 'Connexion Orange réussie.'
            : 'Connexion Orange réussie : $units SMS restants.',
      );
    } on Object catch (e) {
      _snack('Vérification impossible : $e');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(orangeSmsConfigProvider).value;
    if (!_filled) {
      _filled = true;
      _id.text = current?.clientId ?? '';
      _sender.text =
          current?.senderNumber ?? OrangeSmsConfig.defaultSenderNumber;
      _name.text = current?.senderName ?? '';
    }
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Créez une application sur developer.orange.com, abonnez-la à '
            '« SMS Cameroun », achetez un pack, puis copiez ici le Client ID '
            'et le Client Secret (rubrique My Apps).',
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('orange-client-id'),
            controller: _id,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Client ID'),
            validator: (v) => OrangeSmsConfig.validateCredential(v ?? ''),
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('orange-client-secret'),
            controller: _secret,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Client Secret',
              hintText: current == null
                  ? null
                  : 'Laisser vide pour garder ${current.maskedSecret}',
            ),
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty && current != null) return null;
              return OrangeSmsConfig.validateCredential(value);
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _sender,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Numéro d’émission',
              helperText: '2370000 pour le Cameroun (fixé par Orange).',
            ),
            validator: (v) => OrangeSmsConfig.validateSenderNumber(v ?? ''),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Nom d’expéditeur (facultatif)',
              helperText: 'Ex. MONRESTO. Doit d’abord être validé par Orange.',
            ),
            validator: (v) => OrangeSmsConfig.validateSenderName(v ?? ''),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('orange-save'),
            onPressed: () => _save(current),
            icon: const Icon(Icons.save),
            label: const Text('Enregistrer'),
          ),
          if (current != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _checkCredit(current),
              icon: const Icon(Icons.account_balance_wallet_outlined),
              label: const Text('Vérifier la connexion et le crédit'),
            ),
            TextButton(
              onPressed: () async {
                await ref.read(orangeSmsConfigProvider.notifier).clear();
                _snack('Identifiants Orange supprimés de cet appareil.');
              },
              child: const Text('Supprimer les identifiants'),
            ),
          ],
        ],
      ),
    );
  }
}

class _TwilioForm extends ConsumerStatefulWidget {
  const _TwilioForm();

  @override
  ConsumerState<_TwilioForm> createState() => _TwilioFormState();
}

class _TwilioFormState extends ConsumerState<_TwilioForm> {
  final _formKey = GlobalKey<FormState>();
  final _sid = TextEditingController();
  final _token = TextEditingController();
  final _sms = TextEditingController();
  final _whatsapp = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    for (final c in [_sid, _token, _sms, _whatsapp]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(TwilioConfig? current) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final token = _token.text.trim();
    await ref
        .read(twilioConfigProvider.notifier)
        .save(
          TwilioConfig(
            accountSid: _sid.text.trim(),
            authToken: token.isEmpty ? current!.authToken : token,
            smsFrom: _sms.text.trim(),
            whatsappFrom: _whatsapp.text.trim(),
          ),
        );
    _token.clear();
    _snack('Identifiants Twilio enregistrés.');
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(twilioConfigProvider).value;
    if (!_filled) {
      _filled = true;
      _sid.text = current?.accountSid ?? '';
      _sms.text = current?.smsFrom ?? '';
      _whatsapp.text = current?.whatsappFrom ?? '';
    }
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Console Twilio › Account Info. Pour WhatsApp, le numéro doit '
            'être un expéditeur WhatsApp Business validé ; hors des 24 h '
            'suivant un message du client, seuls les modèles approuvés par '
            'Meta passent.',
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('twilio-sid'),
            controller: _sid,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Account SID'),
            validator: (v) => TwilioConfig.validateSid(v ?? ''),
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('twilio-token'),
            controller: _token,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Auth Token',
              hintText: current == null
                  ? null
                  : 'Laisser vide pour garder ${current.maskedToken}',
            ),
            validator: (v) {
              final value = v?.trim() ?? '';
              if (value.isEmpty && current != null) return null;
              return TwilioConfig.validateToken(value);
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const Key('twilio-sms-from'),
            controller: _sms,
            decoration: const InputDecoration(
              labelText: 'Expéditeur SMS',
              helperText: 'Numéro Twilio (+…) ou nom alphanumérique.',
            ),
            validator: (v) => TwilioConfig.validateSmsFrom(v ?? ''),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _whatsapp,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Numéro WhatsApp Business (facultatif)',
            ),
            validator: (v) => TwilioConfig.validateWhatsappFrom(v ?? ''),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('twilio-save'),
            onPressed: () => _save(current),
            icon: const Icon(Icons.save),
            label: const Text('Enregistrer'),
          ),
          if (current != null)
            TextButton(
              onPressed: () async {
                await ref.read(twilioConfigProvider.notifier).clear();
                _snack('Identifiants Twilio supprimés de cet appareil.');
              },
              child: const Text('Supprimer les identifiants'),
            ),
        ],
      ),
    );
  }
}

/// Message d'essai vers un numéro quelconque, hors file d'attente.
class _TestMessage extends ConsumerStatefulWidget {
  const _TestMessage();

  @override
  ConsumerState<_TestMessage> createState() => _TestMessageState();
}

class _TestMessageState extends ConsumerState<_TestMessage> {
  final _phone = TextEditingController();
  MessageChannel _channel = MessageChannel.sms;
  bool _busy = false;
  String? _result;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final to = PhoneNumber.normalize(_phone.text);
    if (to == null) {
      setState(() => _result = 'Numéro camerounais invalide.');
      return;
    }
    setState(() => _busy = true);
    final result = await ref
        .read(messagingProviderProvider)
        .send(
          channel: _channel,
          to: to,
          body: 'Gestia : message d’essai. Vos SMS clients sont prêts.',
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result.isSent
          ? 'Message d’essai envoyé à ${PhoneNumber.format(to)}.'
          : 'Échec : ${result.error}';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Message d’essai', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<MessageChannel>(
          segments: const [
            ButtonSegment(value: MessageChannel.sms, label: Text('SMS')),
            ButtonSegment(
              value: MessageChannel.whatsapp,
              label: Text('WhatsApp'),
            ),
          ],
          selected: {_channel},
          onSelectionChanged: (s) => setState(() => _channel = s.first),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('messaging-test-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Votre numéro'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('messaging-test-send'),
          onPressed: _busy ? null : _send,
          icon: const Icon(Icons.send),
          label: const Text('Envoyer un essai'),
        ),
        if (_result != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_result!),
          ),
      ],
    );
  }
}
