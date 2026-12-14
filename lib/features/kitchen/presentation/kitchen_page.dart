import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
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

  /// Largeur cible d'un bon ; le nombre de colonnes suit la largeur de
  /// l'écran, sans jamais rétrécir un bon sous [_minCardWidth] (un seul bon
  /// par ligne sur téléphone).
  static const _cardWidth = 320.0;
  static const _minCardWidth = 260.0;
  static const _padding = 20.0;
  static const _spacing = 14.0;

  static int _columns(double width) {
    final available = width - 2 * _padding + _spacing;
    final count = (available / (_cardWidth + _spacing)).ceil();
    for (var n = count; n > 1; n--) {
      if (available / n - _spacing >= _minCardWidth) return n;
    }
    return 1;
  }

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
        return ColoredBox(
          color: GestiaPalette.of(context).canvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Title(),
              _FilterBar(tickets: all, selected: filter),
              Expanded(
                child: shown.isEmpty
                    ? _EmptyBoard(filtered: filter != null)
                    : LayoutBuilder(
                        builder: (context, constraints) => GridView.builder(
                          padding: const EdgeInsets.all(_padding),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _columns(constraints.maxWidth),
                                mainAxisExtent: 360,
                                crossAxisSpacing: _spacing,
                                mainAxisSpacing: _spacing,
                              ),
                          itemCount: shown.length,
                          itemBuilder: (_, i) => KitchenTicketCard(
                            key: ValueKey(shown[i].orderId),
                            ticket: shown[i],
                            now: now,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Titre de la maquette V1, avec le rappel du fonctionnement hors ligne.
class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Commandes en cuisine',
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(
            'Les tickets arrivent par le Wi-Fi du restaurant, même sans '
            'Internet.',
            style: text.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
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
