import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_actions.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:material_ui/material_ui.dart';

/// Bon de cuisine, d'après la maquette V1 : en-tête coloré selon l'étape
/// (table, étape, attente), plats en gros caractères, consignes en encadré,
/// grand bouton d'action. Un bon en retard est entouré de rouge.
///
/// Toucher un plat le fait avancer d'une étape ; un appui long le fait
/// revenir en arrière en cas d'erreur.
class KitchenTicketCard extends ConsumerWidget {
  const KitchenTicketCard({required this.ticket, required this.now, super.key});

  final KitchenTicket ticket;
  final DateTime now;

  static const _border = Color(0xFFE4E2DC);
  static const _late = Color(0xFFD96A00);
  static const _critical = Color(0xFFC62828);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final colors = kitchenStatusColors(ticket.status);
    final urgency = ticket.urgencyAt(now);
    final where = ticket.tableLabel ?? orderTypeLabel(ticket.type);
    final borderColor = switch (urgency) {
      KitchenUrgency.critical => _critical,
      KitchenUrgency.late => _late,
      KitchenUrgency.normal => _border,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor,
          width: urgency == KitchenUrgency.normal ? 1 : 3,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: colors.header,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            where,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleLarge?.copyWith(
                              color: colors.onHeader,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          'n° ${ticket.ticketNumber}',
                          style: text.bodySmall?.copyWith(
                            color: colors.onHeader,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${kitchenStatusLabel(ticket.status)} · '
                      '${_formatWait(ticket.waitingAt(now))}',
                      style: text.titleSmall?.copyWith(
                        color: colors.onHeader,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  for (final line in ticket.lines)
                    _LineTile(line: line, isAddition: ticket.isAddition(line)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.button,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  textStyle: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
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
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${line.quantity} × '),
                        TextSpan(text: line.name),
                      ],
                    ),
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      decoration: done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _StatusChip(status: line.status),
              ],
            ),
            if (isAddition)
              Text(
                'Ajout',
                style: text.labelSmall?.copyWith(
                  color: const Color(0xFF8A4100),
                  fontWeight: FontWeight.bold,
                ),
              ),
            if (note != null)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1E0),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  note,
                  style: text.bodyMedium?.copyWith(
                    color: const Color(0xFF8A4100),
                  ),
                ),
              ),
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
    final colors = kitchenStatusColors(status);
    // L'en-tête « À préparer » est sombre : en pastille on reste clair.
    final (background, foreground) = status == KitchenStatus.pending
        ? (const Color(0xFFEDEBE6), const Color(0xFF1C1F1A))
        : (colors.header, colors.onHeader);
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
