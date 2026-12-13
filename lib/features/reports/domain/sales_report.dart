import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';
import 'package:meta/meta.dart';

/// Période d'un rapport, en heure locale de l'appareil.
enum ReportPeriod {
  today('Aujourd’hui', 1),
  last7Days('7 jours', 7),
  last30Days('30 jours', 30);

  ReportPeriod(this.label, this.days);

  final String label;
  final int days;

  /// Bornes [début, fin[ en UTC, journées entières locales.
  (DateTime, DateTime) range(DateTime nowUtc) {
    final local = nowUtc.toLocal();
    final end = DateTime(local.year, local.month, local.day + 1);
    final start = DateTime(local.year, local.month, local.day - days + 1);
    return (start.toUtc(), end.toUtc());
  }
}

// --- Données d'entrée (lues en base) ----------------------------------------

@immutable
class ReportOrder {
  const ReportOrder({
    required this.id,
    required this.ticketNumber,
    required this.status,
    required this.staffId,
    required this.totalXaf,
    required this.closedAt,
  });

  final String id;
  final String ticketNumber;
  final OrderStatus status;
  final String staffId;
  final int totalXaf;
  final DateTime closedAt;
}

@immutable
class ReportLine {
  const ReportLine({
    required this.orderId,
    required this.name,
    required this.quantity,
    required this.unitPriceXaf,
  });

  final String orderId;
  final String name;
  final int quantity;
  final int unitPriceXaf;
}

@immutable
class ReportPayment {
  const ReportPayment({
    required this.orderId,
    required this.method,
    required this.amountXaf,
  });

  final String orderId;
  final PaymentMethod method;
  final int amountXaf;
}

// --- Résultat ---------------------------------------------------------------

@immutable
class DaySales {
  const DaySales({
    required this.day,
    required this.revenueXaf,
    required this.tickets,
  });

  factory DaySales.fromJson(Map<String, Object?> j) => DaySales(
    day: j['day']! as String,
    revenueXaf: j['revenueXaf']! as int,
    tickets: j['tickets']! as int,
  );

  /// Jour local `AAAA-MM-JJ`.
  final String day;
  final int revenueXaf;
  final int tickets;

  Map<String, Object?> toJson() => {
    'day': day,
    'revenueXaf': revenueXaf,
    'tickets': tickets,
  };
}

@immutable
class ItemSales {
  const ItemSales({
    required this.name,
    required this.quantity,
    required this.revenueXaf,
  });

  factory ItemSales.fromJson(Map<String, Object?> j) => ItemSales(
    name: j['name']! as String,
    quantity: j['quantity']! as int,
    revenueXaf: j['revenueXaf']! as int,
  );

  final String name;
  final int quantity;
  final int revenueXaf;

  Map<String, Object?> toJson() => {
    'name': name,
    'quantity': quantity,
    'revenueXaf': revenueXaf,
  };
}

@immutable
class PaymentSales {
  const PaymentSales({
    required this.method,
    required this.amountXaf,
    required this.count,
  });

  factory PaymentSales.fromJson(Map<String, Object?> j) => PaymentSales(
    method: PaymentMethod.values.byName(j['method']! as String),
    amountXaf: j['amountXaf']! as int,
    count: j['count']! as int,
  );

  final PaymentMethod method;
  final int amountXaf;
  final int count;

  String get label => method.label;

  Map<String, Object?> toJson() => {
    'method': method.name,
    'amountXaf': amountXaf,
    'count': count,
  };
}

@immutable
class StaffSales {
  const StaffSales({
    required this.staffId,
    required this.name,
    required this.revenueXaf,
    required this.tickets,
    required this.cancelledCount,
    required this.cancelledXaf,
    required this.discountXaf,
  });

  factory StaffSales.fromJson(Map<String, Object?> j) => StaffSales(
    staffId: j['staffId']! as String,
    name: j['name']! as String,
    revenueXaf: j['revenueXaf']! as int,
    tickets: j['tickets']! as int,
    cancelledCount: j['cancelledCount']! as int,
    cancelledXaf: j['cancelledXaf']! as int,
    discountXaf: j['discountXaf']! as int,
  );

  final String staffId;
  final String name;
  final int revenueXaf;
  final int tickets;
  final int cancelledCount;
  final int cancelledXaf;
  final int discountXaf;

  Map<String, Object?> toJson() => {
    'staffId': staffId,
    'name': name,
    'revenueXaf': revenueXaf,
    'tickets': tickets,
    'cancelledCount': cancelledCount,
    'cancelledXaf': cancelledXaf,
    'discountXaf': discountXaf,
  };
}

@immutable
class Cancellation {
  const Cancellation({
    required this.ticketNumber,
    required this.staffName,
    required this.amountXaf,
    required this.at,
    this.reason,
  });

  factory Cancellation.fromJson(Map<String, Object?> j) => Cancellation(
    ticketNumber: j['ticketNumber']! as String,
    staffName: j['staffName']! as String,
    amountXaf: j['amountXaf']! as int,
    at: DateTime.parse(j['at']! as String),
    reason: j['reason'] as String?,
  );

  final String ticketNumber;
  final String staffName;
  final int amountXaf;
  final DateTime at;
  final String? reason;

  Map<String, Object?> toJson() => {
    'ticketNumber': ticketNumber,
    'staffName': staffName,
    'amountXaf': amountXaf,
    'at': at.toUtc().toIso8601String(),
    'reason': reason,
  };
}

/// Rapport de ventes d'une période. Sérialisable : c'est aussi ce que le
/// propriétaire consulte à distance.
@immutable
class SalesReport {
  const SalesReport({
    required this.from,
    required this.to,
    required this.revenueXaf,
    required this.ticketCount,
    required this.discountXaf,
    required this.byDay,
    required this.byItem,
    required this.byPayment,
    required this.byStaff,
    required this.cancellations,
  });

  factory SalesReport.fromJson(Map<String, Object?> j) {
    List<Map<String, Object?>> list(String key) => [
      for (final e in j[key]! as List) (e as Map).cast<String, Object?>(),
    ];
    return SalesReport(
      from: DateTime.parse(j['from']! as String),
      to: DateTime.parse(j['to']! as String),
      revenueXaf: j['revenueXaf']! as int,
      ticketCount: j['ticketCount']! as int,
      discountXaf: j['discountXaf']! as int,
      byDay: list('byDay').map(DaySales.fromJson).toList(),
      byItem: list('byItem').map(ItemSales.fromJson).toList(),
      byPayment: list('byPayment').map(PaymentSales.fromJson).toList(),
      byStaff: list('byStaff').map(StaffSales.fromJson).toList(),
      cancellations: list('cancellations').map(Cancellation.fromJson).toList(),
    );
  }

  final DateTime from;
  final DateTime to;

  /// Chiffre d'affaires TTC des tickets payés (points de fidélité inclus).
  final int revenueXaf;
  final int ticketCount;

  /// Réductions accordées (points de fidélité en V1).
  final int discountXaf;
  final List<DaySales> byDay;
  final List<ItemSales> byItem;
  final List<PaymentSales> byPayment;
  final List<StaffSales> byStaff;
  final List<Cancellation> cancellations;

  int get averageTicketXaf =>
      ticketCount == 0 ? 0 : (revenueXaf / ticketCount).round();

  int get cancelledXaf => cancellations.fold(0, (s, c) => s + c.amountXaf);

  Map<String, Object?> toJson() => {
    'from': from.toUtc().toIso8601String(),
    'to': to.toUtc().toIso8601String(),
    'revenueXaf': revenueXaf,
    'ticketCount': ticketCount,
    'discountXaf': discountXaf,
    'byDay': [for (final e in byDay) e.toJson()],
    'byItem': [for (final e in byItem) e.toJson()],
    'byPayment': [for (final e in byPayment) e.toJson()],
    'byStaff': [for (final e in byStaff) e.toJson()],
    'cancellations': [for (final e in cancellations) e.toJson()],
  };
}

/// Calcul du rapport à partir des tickets clos de la période (fonction
/// pure, testée sans base de données).
abstract final class SalesReportBuilder {
  static SalesReport build({
    required DateTime from,
    required DateTime to,
    required List<ReportOrder> orders,
    required List<ReportLine> lines,
    required List<ReportPayment> payments,
    required Map<String, String> staffNames,
    Map<String, String> cancellationReasons = const {},
  }) {
    final inPeriod = [
      for (final o in orders)
        if (!o.closedAt.isBefore(from) && o.closedAt.isBefore(to)) o,
    ];
    final paid = [
      for (final o in inPeriod)
        if (o.status == OrderStatus.paid) o,
    ];
    final cancelled = [
      for (final o in inPeriod)
        if (o.status == OrderStatus.cancelled) o,
    ]..sort((a, b) => b.closedAt.compareTo(a.closedAt));
    final paidIds = {for (final o in paid) o.id};
    final orderById = {for (final o in inPeriod) o.id: o};

    // Par jour (tous les jours de la période, même vides).
    final days = <String, (int, int)>{};
    for (
      var d = from.toLocal();
      d.isBefore(to.toLocal());
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      days[_dayKey(d)] = (0, 0);
    }
    for (final o in paid) {
      final key = _dayKey(o.closedAt.toLocal());
      final (revenue, tickets) = days[key] ?? (0, 0);
      days[key] = (revenue + o.totalXaf, tickets + 1);
    }

    // Par article.
    final items = <String, (int, int)>{};
    for (final l in lines) {
      if (!paidIds.contains(l.orderId)) continue;
      final (qty, revenue) = items[l.name] ?? (0, 0);
      items[l.name] = (qty + l.quantity, revenue + l.quantity * l.unitPriceXaf);
    }

    // Par moyen de paiement, et réductions par employé.
    final methods = <PaymentMethod, (int, int)>{};
    final discountByStaff = <String, int>{};
    var discount = 0;
    for (final p in payments) {
      if (!paidIds.contains(p.orderId)) continue;
      final (amount, count) = methods[p.method] ?? (0, 0);
      methods[p.method] = (amount + p.amountXaf, count + 1);
      if (p.method == PaymentMethod.loyalty) {
        discount += p.amountXaf;
        final staff = orderById[p.orderId]!.staffId;
        discountByStaff[staff] = (discountByStaff[staff] ?? 0) + p.amountXaf;
      }
    }

    // Par employé.
    final staffIds = {for (final o in inPeriod) o.staffId};
    final byStaff = [
      for (final id in staffIds)
        StaffSales(
          staffId: id,
          name: staffNames[id] ?? 'Inconnu',
          revenueXaf: paid
              .where((o) => o.staffId == id)
              .fold(0, (s, o) => s + o.totalXaf),
          tickets: paid.where((o) => o.staffId == id).length,
          cancelledCount: cancelled.where((o) => o.staffId == id).length,
          cancelledXaf: cancelled
              .where((o) => o.staffId == id)
              .fold(0, (s, o) => s + o.totalXaf),
          discountXaf: discountByStaff[id] ?? 0,
        ),
    ]..sort((a, b) => b.revenueXaf.compareTo(a.revenueXaf));

    return SalesReport(
      from: from,
      to: to,
      revenueXaf: paid.fold(0, (s, o) => s + o.totalXaf),
      ticketCount: paid.length,
      discountXaf: discount,
      byDay: [
        for (final MapEntry(:key, :value) in days.entries)
          DaySales(day: key, revenueXaf: value.$1, tickets: value.$2),
      ]..sort((a, b) => a.day.compareTo(b.day)),
      byItem: [
        for (final MapEntry(:key, :value) in items.entries)
          ItemSales(name: key, quantity: value.$1, revenueXaf: value.$2),
      ]..sort((a, b) => b.revenueXaf.compareTo(a.revenueXaf)),
      byPayment: [
        for (final MapEntry(:key, :value) in methods.entries)
          PaymentSales(method: key, amountXaf: value.$1, count: value.$2),
      ]..sort((a, b) => b.amountXaf.compareTo(a.amountXaf)),
      byStaff: byStaff,
      cancellations: [
        for (final o in cancelled)
          Cancellation(
            ticketNumber: o.ticketNumber,
            staffName: staffNames[o.staffId] ?? 'Inconnu',
            amountXaf: o.totalXaf,
            at: o.closedAt,
            reason: cancellationReasons[o.id],
          ),
      ],
    );
  }

  static String _dayKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}
