import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_actions.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_providers.dart';
import 'package:gestia/features/kitchen/presentation/widgets/kitchen_ticket_card.dart';
import 'package:material_ui/material_ui.dart';

/// Écran cuisine (KDS) : les bons reçus de la caisse et des tablettes par
/// le réseau local, du plus ancien au plus récent.
class KitchenPage extends ConsumerWidget {
  const KitchenPage({super.key});

  /// Largeur d'un bon ; le nombre de colonnes suit la largeur de l'écran.
  static const _cardWidth = 320.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tickets = ref.watch(kitchenTicketsProvider);
    final filter = ref.watch(kitchenFilterProvider);
    final now = ref.watch(kitchenNowProvider).value ?? DateTime.now().toUtc();

    return tickets.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erreur de lecture des bons : $e')),
      data: (all) {
        final shown = filter == null
            ? all
            : all.where((t) => t.status == filter).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _FilterBar(tickets: all, selected: filter),
            const Divider(height: 1),
            Expanded(
              child: shown.isEmpty
                  ? _EmptyBoard(filtered: filter != null)
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: _cardWidth,
                            mainAxisExtent: 360,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                      itemCount: shown.length,
                      itemBuilder: (_, i) => KitchenTicketCard(
                        key: ValueKey(shown[i].orderId),
                        ticket: shown[i],
                        now: now,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.tickets, required this.selected});

  final List<KitchenTicket> tickets;
  final KitchenStatus? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int count(KitchenStatus status) =>
        tickets.where((t) => t.status == status).length;

    void select(KitchenStatus? status) =>
        ref.read(kitchenFilterProvider.notifier).current = status;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          ChoiceChip(
            label: Text('Tous (${tickets.length})'),
            selected: selected == null,
            onSelected: (_) => select(null),
          ),
          for (final status in KitchenStatus.values.where((s) => s.isOnBoard))
            ChoiceChip(
              label: Text('${kitchenStatusLabel(status)} (${count(status)})'),
              selected: selected == status,
              onSelected: (_) => select(status),
            ),
        ],
      ),
    );
  }
}

class _EmptyBoard extends StatelessWidget {
  const _EmptyBoard({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.soup_kitchen,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(
            filtered ? 'Aucun bon à cette étape.' : 'Aucun bon en attente.',
            style: text.titleMedium,
          ),
          const SizedBox(height: 4),
          const Text(
            'Les commandes envoyées depuis la caisse s’affichent ici, '
            'même sans Internet.',
          ),
        ],
      ),
    );
  }
}
