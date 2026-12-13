import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 13, 12);

  KitchenLine line(KitchenStatus status, {int minutes = 0}) => KitchenLine(
    id: '$status-$minutes',
    name: 'Eru',
    quantity: 1,
    status: status,
    sentAt: t0.add(Duration(minutes: minutes)),
  );

  KitchenTicket ticket(List<KitchenLine> lines) => KitchenTicket(
    orderId: 'o1',
    ticketNumber: 'C1-0001',
    type: OrderType.dineIn,
    lines: lines,
  );

  test('les étapes s’enchaînent dans l’ordre', () {
    expect(KitchenStatus.pending.next, KitchenStatus.preparing);
    expect(KitchenStatus.ready.next, KitchenStatus.served);
    expect(KitchenStatus.served.next, isNull);
    expect(KitchenStatus.pending.previous, isNull);
    expect(KitchenStatus.ready.previous, KitchenStatus.preparing);
  });

  test('un bon prend l’étape de son plat le moins avancé', () {
    final t = ticket([
      line(KitchenStatus.ready),
      line(KitchenStatus.preparing, minutes: 5),
    ]);
    expect(t.status, KitchenStatus.preparing);
    expect(t.isReady, isFalse);
    expect(t.sentAt, t0);
    expect(t.isAddition(t.lines.last), isTrue);
    expect(t.isAddition(t.lines.first), isFalse);
  });

  test('signale les bons en retard, sauf ceux déjà prêts', () {
    final t = ticket([line(KitchenStatus.pending)]);
    expect(
      t.urgencyAt(t0.add(const Duration(minutes: 14))),
      KitchenUrgency.normal,
    );
    expect(
      t.urgencyAt(t0.add(const Duration(minutes: 15))),
      KitchenUrgency.late,
    );
    expect(
      t.urgencyAt(t0.add(const Duration(minutes: 30))),
      KitchenUrgency.critical,
    );
    expect(t.waitingAt(t0.subtract(const Duration(minutes: 1))), Duration.zero);

    final ready = ticket([line(KitchenStatus.ready)]);
    expect(
      ready.urgencyAt(t0.add(const Duration(hours: 1))),
      KitchenUrgency.normal,
    );
  });
}
