import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/customers/presentation/widgets/customer_picker_dialog.dart';
import 'package:gestia/features/customers/presentation/widgets/loyalty_redeem_dialog.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/presentation/widgets/room_charge_dialog.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/presentation/widgets/mobile_money_attention_banner.dart';
import 'package:gestia/features/payments/presentation/widgets/mobile_money_payment_dialog.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:gestia/features/pos/presentation/pos_actions.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
import 'package:gestia/features/pos/presentation/widgets/cash_payment_dialog.dart';
import 'package:gestia/features/pos/presentation/widgets/new_order_dialog.dart';
import 'package:gestia/features/pos/presentation/widgets/payment_method_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Ticket en cours : lignes, quantités, total, envoi en cuisine et
/// encaissement.
class TicketPanel extends ConsumerWidget {
  const TicketPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(currentOrderProvider);
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(order.value),
          const Divider(height: 1),
          const MobileMoneyAttentionBanner(),
          if (order.value case final current? when current.isActive)
            _CustomerBar(current),
          Expanded(
            child: order.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => Center(child: Text('Erreur : $error')),
              data: (order) => order == null || order.isEmpty
                  ? const _EmptyTicket()
                  : _Lines(order),
            ),
          ),
          if (order.value case final current?) ...[
            const Divider(height: 1),
            _Footer(current),
          ],
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.order);

  final PosOrder? order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeOrdersProvider).value ?? const [];
    final order = this.order;
    final subtitle = order == null
        ? 'Aucun ticket ouvert'
        : [orderTypeLabel(order.type), ?order.tableLabel].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order == null ? 'Ticket' : 'Ticket n° ${order.ticketNumber}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),
          IconButton.outlined(
            tooltip: 'Tickets en cours',
            onPressed: active.isEmpty
                ? null
                : () => showModalBottomSheet<void>(
                    context: context,
                    builder: (_) => const _ActiveOrdersSheet(),
                  ),
            icon: Badge.count(
              count: active.length,
              isLabelVisible: active.isNotEmpty,
              child: const Icon(Icons.receipt_long),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            tooltip: 'Nouveau ticket',
            onPressed: () => _newOrder(context, ref),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  Future<void> _newOrder(BuildContext context, WidgetRef ref) async {
    final repository = await ref.read(posRepositoryProvider.future);
    final tables = await repository.tables();
    if (!context.mounted) return;
    final choice = await showDialog<NewOrderChoice>(
      context: context,
      builder: (_) => NewOrderDialog(tables: tables),
    );
    if (choice == null || !context.mounted) return;
    final id = await runPosAction(
      context,
      ref,
      (r) => r.openOrder(type: choice.type, tableId: choice.tableId),
    );
    if (id != null) ref.read(currentOrderIdProvider.notifier).current = id;
  }
}

class _ActiveOrdersSheet extends ConsumerWidget {
  const _ActiveOrdersSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(activeOrdersProvider).value ?? const [];
    final current = ref.watch(currentOrderIdProvider);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Tickets en cours')),
          for (final o in orders)
            ListTile(
              selected: o.id == current,
              leading: Icon(
                o.status == OrderStatus.sentToKitchen
                    ? Icons.soup_kitchen
                    : Icons.edit_note,
              ),
              title: Text(
                [
                  o.ticketNumber,
                  o.tableLabel ?? orderTypeLabel(o.type),
                ].join(' · '),
              ),
              subtitle: Text('${o.itemCount} article(s)'),
              trailing: Text(formatXaf(o.totalXaf)),
              onTap: () {
                ref.read(currentOrderIdProvider.notifier).current = o.id;
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }
}

class _EmptyTicket extends StatelessWidget {
  const _EmptyTicket();

  @override
  Widget build(BuildContext context) => const EmptyState(
    icon: Icons.receipt_long_outlined,
    title: 'Touchez un plat pour l’ajouter au ticket.',
    message: 'Le ticket s’enregistre sur cet appareil, même sans Internet.',
  );
}

class _Lines extends ConsumerWidget {
  const _Lines(this.order);

  final PosOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: order.lines.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final line = order.lines[i];
        final editable = order.isActive && !line.isSent;
        Future<void> change(int delta) =>
            runPosAction(context, ref, (r) => r.changeQuantity(line.id, delta));
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      line.isSent
                          ? '${formatXaf(line.unitPriceXaf)} · envoyé'
                          : formatXaf(line.unitPriceXaf),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: line.isSent
                            ? GestiaPalette.of(context).successFg
                            : null,
                        fontWeight: line.isSent ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                ),
              ),
              if (editable)
                IconButton.outlined(
                  tooltip: 'Retirer un ${line.name}',
                  onPressed: () => change(-1),
                  icon: const Icon(Icons.remove),
                )
              else
                Tooltip(
                  message: 'Déjà envoyé en cuisine',
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(
                      Icons.done_all,
                      size: 22,
                      color: GestiaPalette.of(context).brand,
                    ),
                  ),
                ),
              SizedBox(
                width: 32,
                child: Text(
                  '${line.quantity}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (editable)
                IconButton.outlined(
                  tooltip: 'Ajouter un ${line.name}',
                  onPressed: () => change(1),
                  icon: const Icon(Icons.add),
                ),
              SizedBox(
                width: 96,
                child: Text(
                  formatXaf(line.subtotalXaf, withCurrency: false),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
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

class _Footer extends ConsumerWidget {
  const _Footer(this.order);

  final PosOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = GestiaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  'Total',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: p.muted,
                  ),
                ),
              ),
              Text(
                formatXaf(order.totalXaf),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          if (order.hasSentLines && !order.hasUnsentLines)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.successBg,
                borderRadius: BorderRadius.circular(GestiaRadii.sm),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle, size: 20, color: p.successFg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Envoyé en cuisine. Fonctionne aussi sans Internet.',
                      style: TextStyle(
                        color: p.successFg,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                  ),
                  onPressed: order.hasUnsentLines
                      ? () => runPosAction(
                          context,
                          ref,
                          (r) => r.sendToKitchen(order.id),
                        )
                      : null,
                  child: const Text('Envoyer en cuisine'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                  ),
                  onPressed: order.isEmpty ? null : () => _pay(context, ref),
                  child: const Text('Encaisser'),
                ),
              ),
            ],
          ),
          if (!order.hasSentLines)
            TextButton(
              onPressed: () async {
                await runPosAction(context, ref, (r) => r.cancel(order.id));
                ref.read(currentOrderIdProvider.notifier).current = null;
              },
              style: TextButton.styleFrom(foregroundColor: p.dangerFg),
              child: const Text('Annuler le ticket'),
            ),
        ],
      ),
    );
  }

  Future<void> _pay(BuildContext context, WidgetRef ref) async {
    final method = await showDialog<PaymentMethod>(
      context: context,
      builder: (_) => PaymentMethodDialog(totalXaf: order.totalXaf),
    );
    if (method == null || !context.mounted) return;
    switch (method) {
      case PaymentMethod.cash:
        await _payCash(context, ref);
      case PaymentMethod.card || PaymentMethod.loyalty:
        // Carte : pas encore proposée. Points : proposés avec les espèces.
        return;
      case PaymentMethod.orangeMoney:
        await _payMobileMoney(context, ref, MobileMoneyOperator.orangeMoney);
      case PaymentMethod.mtnMobileMoney:
        await _payMobileMoney(context, ref, MobileMoneyOperator.mtnMomo);
      case PaymentMethod.roomCharge:
        await _chargeToRoom(context, ref);
    }
  }

  /// Gestia Hôtel : le ticket va sur la note d'un client en séjour.
  Future<void> _chargeToRoom(BuildContext context, WidgetRef ref) async {
    final stay = await showDialog<Reservation>(
      context: context,
      builder: (_) =>
          RoomChargeDialog(orderId: order.id, totalXaf: order.totalXaf),
    );
    if (stay == null || !context.mounted) return;
    ref.read(currentOrderIdProvider.notifier).current = null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Ticket ${order.ticketNumber} mis sur la chambre '
          '${stay.roomNumber} (${stay.guestName})',
        ),
      ),
    );
  }

  Future<void> _payCash(BuildContext context, WidgetRef ref) async {
    final program = ref.read(loyaltyProgramProvider);
    var redeem = 0;
    if (order.customer case final customer?
        when program.maxRedeemable(
              balance: customer.loyaltyPoints,
              totalXaf: order.totalXaf,
            ) >
            0) {
      final choice = await showDialog<int>(
        context: context,
        builder: (_) => LoyaltyRedeemDialog(
          program: program,
          balance: customer.loyaltyPoints,
          totalXaf: order.totalXaf,
        ),
      );
      if (choice == null || !context.mounted) return;
      redeem = choice;
    }
    final due = order.totalXaf - program.discountXaf(redeem);
    final received = await showDialog<int>(
      context: context,
      builder: (_) => CashPaymentDialog(totalXaf: due),
    );
    if (received == null || !context.mounted) return;
    final receipt = await runPosAction(
      context,
      ref,
      (r) => r.payCash(order.id, receivedXaf: received, redeemPoints: redeem),
    );
    if (receipt == null || !context.mounted) return;
    ref.read(currentOrderIdProvider.notifier).current = null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Ticket ${receipt.ticketNumber} encaissé · monnaie à rendre : '
          '${formatXaf(receipt.changeXaf)}'
          '${receipt.pointsEarned > 0 ? ' · +${receipt.pointsEarned} pts' : ''}',
        ),
      ),
    );
  }

  Future<void> _payMobileMoney(
    BuildContext context,
    WidgetRef ref,
    MobileMoneyOperator operator,
  ) async {
    final tx = await showDialog<MobileMoneyTransaction>(
      context: context,
      barrierDismissible: false,
      builder: (_) => MobileMoneyPaymentDialog(
        orderId: order.id,
        ticketNumber: order.ticketNumber,
        totalXaf: order.totalXaf,
        initialOperator: operator,
      ),
    );
    if (tx == null || !context.mounted) return;
    ref.read(currentOrderIdProvider.notifier).current = null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tx.status == MobileMoneyStatus.toReconcile
              ? 'Ticket ${order.ticketNumber} encaissé · ${tx.operator.label}, '
                    'référence à vérifier au retour d’Internet'
              : 'Ticket ${order.ticketNumber} payé par ${tx.operator.label}',
        ),
      ),
    );
  }
}

/// Client du ticket : recherche par numéro, solde de points.
class _CustomerBar extends ConsumerWidget {
  const _CustomerBar(this.order);

  final PosOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = order.customer;
    final p = GestiaPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: customer == null
          ? Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('ticket-attach-customer'),
                onPressed: () => _pick(context, ref),
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Associer un client'),
              ),
            )
          : Row(
              children: [
                Icon(Icons.person, color: p.successFg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    customer.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: p.warningBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${customer.loyaltyPoints} pts',
                    style: TextStyle(
                      color: p.warningFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Retirer le client',
                  icon: const Icon(Icons.close),
                  onPressed: () => runPosAction(
                    context,
                    ref,
                    (r) => r.attachCustomer(order.id, null),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final picked = await showDialog<Customer>(
      context: context,
      builder: (_) => const CustomerPickerDialog(),
    );
    if (picked == null || !context.mounted) return;
    await runPosAction(
      context,
      ref,
      (r) => r.attachCustomer(order.id, picked.id),
    );
  }
}
