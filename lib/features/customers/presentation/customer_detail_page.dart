import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/customers/presentation/customers_page.dart';
import 'package:gestia/features/customers/presentation/widgets/customer_form_dialog.dart';
import 'package:gestia/features/customers/presentation/widgets/send_message_dialog.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:material_ui/material_ui.dart';

/// Fiche client : coordonnées, consentement, historique d'achats, points
/// et messages.
class CustomerDetailPage extends ConsumerWidget {
  const CustomerDetailPage(this.customerId, {super.key});

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(customerProvider(customerId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fiche client'),
        actions: [
          if (customer.value case final c?) ...[
            IconButton(
              tooltip: 'Modifier',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showDialog<Customer>(
                context: context,
                builder: (_) => CustomerFormDialog(customer: c),
              ),
            ),
            IconButton(
              key: const Key('customer-send-message'),
              tooltip: 'Envoyer un message',
              icon: const Icon(Icons.sms_outlined),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => SendMessageDialog(customer: c),
              ),
            ),
          ],
        ],
      ),
      body: customer.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Erreur : $error')),
        data: (c) => c == null
            ? const Center(child: Text('Client introuvable.'))
            : DefaultTabController(
                length: 3,
                child: Column(
                  children: [
                    _Summary(c),
                    const TabBar(
                      tabs: [
                        Tab(text: 'Achats'),
                        Tab(text: 'Points'),
                        Tab(text: 'Messages'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _Tickets(c.id),
                          _Loyalty(c.id),
                          _Messages(c.id),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Summary extends ConsumerWidget {
  const _Summary(this.c);

  final Customer c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    final phone = c.phone;
    final notes = c.notes;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CustomerAvatar(c.fullName, radius: 28),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.fullName,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (phone != null) Text(PhoneNumber.format(phone)),
                  ],
                ),
              ),
              PointsPill(c.loyaltyPoints, palette: p),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 8,
            children: [
              _Stat('Visites', '${c.visitCount}'),
              _Stat('Total dépensé', formatXaf(c.totalSpentXaf)),
              _Stat(
                'Panier moyen',
                c.visitCount == 0
                    ? '—'
                    : formatXaf(c.totalSpentXaf ~/ c.visitCount),
              ),
              _Stat(
                'Dernière visite',
                c.lastVisitAt == null ? '—' : _date(c.lastVisitAt!),
              ),
            ],
          ),
          if (notes != null) ...[
            const SizedBox(height: 8),
            Text(notes, style: TextStyle(color: p.muted)),
          ],
          SwitchListTile(
            key: const Key('customer-consent-switch'),
            contentPadding: EdgeInsets.zero,
            value: c.marketingConsent,
            title: const Text('Accepte les offres par SMS / WhatsApp'),
            subtitle: Text(
              c.consentUpdatedAt == null
                  ? 'Jamais donné'
                  : 'Mis à jour le ${_date(c.consentUpdatedAt!)}',
            ),
            onChanged: (v) async {
              final repository = await ref.read(
                customerRepositoryProvider.future,
              );
              await repository.setMarketingConsent(c.id, consent: v);
            },
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _Tickets extends ConsumerWidget {
  const _Tickets(this.customerId);

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(customerTicketsProvider(customerId)).value;
    if (tickets == null) return const SizedBox.shrink();
    if (tickets.isEmpty) {
      return const Center(child: Text('Aucun achat pour le moment.'));
    }
    return ListView(
      children: [
        for (final t in tickets)
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text('Ticket ${t.ticketNumber}'),
            subtitle: Text(
              '${_date(t.closedAt ?? t.createdAt)} · ${_status(t.status)}',
            ),
            trailing: Text(
              formatXaf(t.totalXaf),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }

  static String _status(OrderStatus s) => switch (s) {
    OrderStatus.open || OrderStatus.sentToKitchen => 'en cours',
    OrderStatus.paid => 'payé',
    OrderStatus.cancelled => 'annulé',
  };
}

class _Loyalty extends ConsumerWidget {
  const _Loyalty(this.customerId);

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(customerLoyaltyProvider(customerId)).value;
    final program = ref.watch(loyaltyProgramProvider);
    if (entries == null) return const SizedBox.shrink();
    return ListView(
      children: [
        ListTile(
          dense: true,
          leading: const Icon(Icons.info_outline),
          title: Text(
            '1 point par tranche de ${formatXaf(program.xafPerPoint)} · '
            '1 point = ${formatXaf(program.pointValueXaf)} · '
            'utilisable dès ${program.minRedeemPoints} points',
          ),
        ),
        if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Aucun point pour le moment.')),
          ),
        for (final e in entries)
          ListTile(
            title: Text(_label(e)),
            subtitle: Text(_date(e.createdAt)),
            trailing: Text(
              '${e.points > 0 ? '+' : ''}${e.points} pts',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  static String _label(LoyaltyEntry e) {
    final ticket = e.ticketNumber == null ? '' : ' · ticket ${e.ticketNumber}';
    return switch (e.kind) {
          LoyaltyKind.earn => 'Points gagnés',
          LoyaltyKind.redeem => 'Points utilisés',
          LoyaltyKind.adjustment => e.note ?? 'Ajustement',
          LoyaltyKind.reversal => e.note ?? 'Points repris (avoir)',
        } +
        ticket;
  }
}

class _Messages extends ConsumerWidget {
  const _Messages(this.customerId);

  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messages = ref.watch(customerMessagesProvider(customerId)).value;
    if (messages == null) return const SizedBox.shrink();
    if (messages.isEmpty) {
      return const Center(child: Text('Aucun message envoyé.'));
    }
    return ListView(
      children: [
        for (final m in messages)
          ListTile(
            leading: Icon(
              m.channel == MessageChannel.whatsapp
                  ? Icons.chat_outlined
                  : Icons.sms_outlined,
            ),
            title: Text(m.body, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${_date(m.createdAt)} · '
              '${m.purpose == MessagePurpose.marketing ? 'Offre' : 'Info'}'
              '${m.lastError == null ? '' : ' · ${m.lastError}'}',
            ),
            trailing: m.status == MessageStatus.failed
                ? TextButton.icon(
                    key: Key('retry-message-${m.id}'),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final report = await retryMessage(ref, m.id);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            report.failed > 0
                                ? 'Nouvel échec : voir le motif.'
                                : report.remaining > 0
                                ? 'En attente du réseau.'
                                : 'Message renvoyé.',
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Échec · Réessayer'),
                  )
                : Text(switch (m.status) {
                    MessageStatus.queued => 'En attente',
                    MessageStatus.sent => 'Envoyé',
                    MessageStatus.failed => 'Échec',
                  }),
          ),
      ],
    );
  }
}

String _date(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}
