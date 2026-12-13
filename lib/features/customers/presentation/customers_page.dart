import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/phone_number.dart';
import 'package:gestia/features/customers/presentation/customer_detail_page.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/customers/presentation/widgets/customer_form_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Fichier clients : recherche, création, accès à la fiche.
class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  String _query = '';

  Future<void> _create() async {
    final created = await showDialog<Customer>(
      context: context,
      builder: (_) => const CustomerFormDialog(),
    );
    if (created != null && mounted) _open(created);
  }

  void _open(Customer c) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CustomerDetailPage(c.id)));

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customerSearchProvider(_query.trim()));
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('customers-search'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Rechercher par nom ou numéro',
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    key: const Key('customers-new'),
                    onPressed: _create,
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Nouveau client'),
                  ),
                ],
              ),
            ),
            const _PendingMessagesBanner(),
            Expanded(
              child: customers.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('Erreur : $error')),
                data: (list) => list.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: _query.trim().isEmpty
                            ? 'Aucun client pour le moment.'
                            : 'Aucun client trouvé.',
                        message:
                            'Ajoutez un client ici ou depuis la caisse, à '
                            'partir de son numéro de téléphone.',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _CustomerTile(
                          customer: list[i],
                          onTap: () => _open(list[i]),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile({required this.customer, required this.onTap});

  final Customer customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    final c = customer;
    final phone = c.phone;
    return Card(
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CustomerAvatar(c.fullName),
        title: Text(
          c.fullName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          [
            if (phone != null) PhoneNumber.format(phone),
            '${c.visitCount} visite${c.visitCount > 1 ? 's' : ''}',
            formatXaf(c.totalSpentXaf),
          ].join(' · '),
        ),
        trailing: PointsPill(c.loyaltyPoints, palette: p),
      ),
    );
  }
}

/// Initiales du client dans un disque.
class CustomerAvatar extends StatelessWidget {
  const CustomerAvatar(this.name, {super.key, this.radius});

  final String name;
  final double? radius;

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    return parts.take(2).map((s) => s[0].toUpperCase()).join();
  }

  @override
  Widget build(BuildContext context) {
    final p = GestiaPalette.of(context);
    return CircleAvatar(
      radius: radius,
      backgroundColor: p.successBg,
      foregroundColor: p.successFg,
      child: Text(
        initials(name),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Solde de points en pastille.
class PointsPill extends StatelessWidget {
  const PointsPill(this.points, {required this.palette, super.key});

  final int points;
  final GestiaPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.warningBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$points pts',
        style: TextStyle(color: palette.warningFg, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Messages en attente d'envoi (hors ligne), avec envoi manuel.
class _PendingMessagesBanner extends ConsumerWidget {
  const _PendingMessagesBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingMessagesProvider).value ?? 0;
    if (pending == 0) return const SizedBox.shrink();
    final p = GestiaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: p.warningBg,
        borderRadius: BorderRadius.circular(12),
        child: ListTile(
          leading: Icon(Icons.schedule_send, color: p.warningFg),
          title: Text(
            '$pending message${pending > 1 ? 's' : ''} en attente d’envoi',
            style: TextStyle(color: p.warningFg, fontWeight: FontWeight.w600),
          ),
          trailing: TextButton(
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final report = await dispatchMessages(ref);
              messenger.showSnackBar(
                SnackBar(
                  content: Text(
                    report.remaining > 0
                        ? 'Fournisseur injoignable : ${report.remaining} '
                              'message(s) restent en attente.'
                        : '${report.sent} message(s) envoyé(s).',
                  ),
                ),
              );
            },
            child: const Text('Envoyer maintenant'),
          ),
        ),
      ),
    );
  }
}
