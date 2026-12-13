import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_actions.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Bon de cuisine : en-tête (ticket, table, chrono), plats, action.
///
/// Toucher un plat le fait avancer d'une étape ; un appui long le fait
/// revenir en arrière en cas d'erreur.
class KitchenTicketCard extends ConsumerWidget {
  const KitchenTicketCard({required this.ticket, required this.now, super.key});

  final KitchenTicket ticket;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final urgency = ticket.urgencyAt(now);
    final (headerColor, onHeader) = ticket.isReady
        ? (Colors.green.shade700, Colors.white)
        : switch (urgency) {
            KitchenUrgency.critical => (scheme.error, scheme.onError),
            KitchenUrgency.late => (Colors.orange.shade800, Colors.white),
            KitchenUrgency.normal => (
              scheme.primaryContainer,
              scheme.onPrimaryContainer,
            ),
          };
    final where = ticket.tableLabel ?? orderTypeLabel(ticket.type);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: headerColor,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: onHeader),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            where,
                            style: text.titleMedium?.copyWith(
                              color: onHeader,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text('n° ${ticket.ticketNumber}'),
                        ],
                      ),
                    ),
                    Icon(Icons.timer_outlined, size: 18, color: onHeader),
                    const SizedBox(width: 4),
                    Text(
                      _formatWait(ticket.waitingAt(now)),
                      style: text.titleMedium?.copyWith(color: onHeader),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (final line in ticket.lines)
            _LineTile(line: line, isAddition: ticket.isAddition(line)),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton(
              onPressed: () => runKitchenAction(
                context,
                ref,
                (r) => r.advanceTicket(ticket.orderId),
              ),
              child: Text(kitchenTicketAction(ticket.status)),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatWait(Duration wait) {
    final minutes = wait.inMinutes;
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
  }
}

class _LineTile extends ConsumerWidget {
  const _LineTile({required this.line, required this.isAddition});

  final KitchenLine line;
  final bool isAddition;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final done = line.status == KitchenStatus.ready;
    final note = line.note;
    return InkWell(
      onTap: () =>
          runKitchenAction(context, ref, (r) => r.advanceLine(line.id)),
      onLongPress: () =>
          runKitchenAction(context, ref, (r) => r.revertLine(line.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 36,
              child: Text(
                '${line.quantity} ×',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.name,
                    style: text.titleMedium?.copyWith(
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (note != null)
                    Text(
                      note,
                      style: text.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  if (isAddition)
                    Text(
                      'Ajout',
                      style: text.labelSmall?.copyWith(
                        color: Colors.orange.shade800,
                      ),
                    ),
                ],
              ),
            ),
            _StatusChip(status: line.status),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final KitchenStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (status) {
      KitchenStatus.pending => (
        scheme.surfaceContainerHighest,
        scheme.onSurface,
      ),
      KitchenStatus.preparing => (Colors.orange.shade100, Colors.brown),
      KitchenStatus.ready ||
      KitchenStatus.served => (Colors.green.shade100, Colors.green.shade900),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          kitchenStatusLabel(status),
          style: TextStyle(color: foreground, fontSize: 12),
        ),
      ),
    );
  }
}
