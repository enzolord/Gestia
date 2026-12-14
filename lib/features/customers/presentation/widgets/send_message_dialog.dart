import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Rédaction d'un SMS / WhatsApp. Le message est mis en file (hors ligne)
/// puis envoyé si le fournisseur répond.
class SendMessageDialog extends ConsumerStatefulWidget {
  const SendMessageDialog({required this.customer, super.key});

  final Customer customer;

  @override
  ConsumerState<SendMessageDialog> createState() => _SendMessageDialogState();
}

class _SendMessageDialogState extends ConsumerState<SendMessageDialog> {
  final _body = TextEditingController();
  MessageChannel _channel = MessageChannel.sms;
  MessagePurpose _purpose = MessagePurpose.transactional;
  String? _error;

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final outbox = await ref.read(messageOutboxProvider.future);
      await outbox.enqueue(
        customerId: widget.customer.id,
        channel: _channel,
        purpose: _purpose,
        body: _body.text,
      );
    } on MessagingException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (mounted) Navigator.of(context).pop();
    final demo =
        ref.read(effectiveMessagingBackendProvider) == MessagingBackend.demo;
    final report = await dispatchMessages(ref);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          report.remaining > 0
              ? 'Hors ligne : message en attente, envoi automatique au '
                    'retour du réseau.'
              : report.failed > 0
              ? 'Échec de l’envoi : motif sur la fiche du client.'
              : demo
              ? 'Mode démonstration : message enregistré, rien n’est parti.'
              : 'Message envoyé.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final consent = widget.customer.marketingConsent;
    return AlertDialog(
      title: Text('Message à ${widget.customer.fullName}'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              const SizedBox(height: 12),
              SegmentedButton<MessagePurpose>(
                segments: [
                  const ButtonSegment(
                    value: MessagePurpose.transactional,
                    label: Text('Information'),
                  ),
                  ButtonSegment(
                    value: MessagePurpose.marketing,
                    label: const Text('Offre'),
                    enabled: consent,
                  ),
                ],
                selected: {_purpose},
                onSelectionChanged: (s) => setState(() => _purpose = s.first),
              ),
              if (!consent)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Offres désactivées : le client n’a pas donné son accord.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('message-body'),
                controller: _body,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(labelText: 'Message'),
              ),
              if (_error case final error?)
                Text(
                  error,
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
          key: const Key('message-send'),
          onPressed: _send,
          child: const Text('Envoyer'),
        ),
      ],
    );
  }
}
