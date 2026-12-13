import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:meta/meta.dart';

/// Montant par moyen de paiement (libellé lisible).
@immutable
class MethodAmount {
  const MethodAmount(this.method, this.amountXaf);

  factory MethodAmount.fromJson(Map<String, Object?> json) =>
      MethodAmount(json['method']! as String, json['amountXaf']! as int);

  final String method;
  final int amountXaf;

  Map<String, Object?> toJson() => {'method': method, 'amountXaf': amountXaf};
}

/// Ticket payé de la période, tel que lu pour la clôture.
@immutable
class ZSale {
  const ZSale({required this.totalXaf, required this.payments});

  final int totalXaf;

  /// Libellé du moyen -> montant. Les points de fidélité sont une remise.
  final List<(String method, int amountXaf, bool isDiscount)> payments;
}

/// Paiement encaissé à la réception (acompte ou solde d'un séjour).
@immutable
class ZReceptionPayment {
  const ZReceptionPayment({
    required this.method,
    required this.amountXaf,
    required this.isCash,
  });

  final String method;
  final int amountXaf;
  final bool isCash;
}

/// Avoir de la période.
@immutable
class ZRefund {
  const ZRefund({
    required this.method,
    required this.amountXaf,
    required this.isCash,
  });

  final String method;
  final int amountXaf;
  final bool isCash;
}

/// Contenu complet et figé d'un rapport Z, seule source pour l'impression
/// et le PDF.
@immutable
class ZReportDocument {
  const ZReportDocument({
    required this.number,
    required this.periodStart,
    required this.closedAt,
    required this.establishment,
    required this.niu,
    required this.closedByName,
    required this.ticketCount,
    required this.grossSalesXaf,
    required this.discountsXaf,
    required this.payments,
    required this.creditNoteCount,
    required this.refunds,
    required this.cancelledCount,
    required this.cancelledXaf,
    required this.tax,
    required this.openingFloatXaf,
    required this.cashSalesXaf,
    required this.cashRefundsXaf,
    required this.countedCashXaf,
    required this.grandTotalXaf,
    this.reception = const [],
    this.receptionCount = 0,
    this.receptionCashXaf = 0,
  });

  factory ZReportDocument.fromJson(Map<String, Object?> json) {
    List<MethodAmount> list(String key) => [
      for (final e in json[key]! as List)
        MethodAmount.fromJson((e as Map).cast<String, Object?>()),
    ];
    final tax = (json['tax']! as Map).cast<String, Object?>();
    final start = json['periodStart'] as String?;
    return ZReportDocument(
      number: json['number']! as String,
      periodStart: start == null ? null : DateTime.parse(start),
      closedAt: DateTime.parse(json['closedAt']! as String),
      establishment: json['establishment']! as String,
      niu: json['niu'] as String?,
      closedByName: json['closedByName']! as String,
      ticketCount: json['ticketCount']! as int,
      grossSalesXaf: json['grossSalesXaf']! as int,
      discountsXaf: json['discountsXaf']! as int,
      payments: list('payments'),
      creditNoteCount: json['creditNoteCount']! as int,
      refunds: list('refunds'),
      cancelledCount: json['cancelledCount']! as int,
      cancelledXaf: json['cancelledXaf']! as int,
      tax: TaxBreakdown(
        exclTaxXaf: tax['exclTaxXaf']! as int,
        vatXaf: tax['vatXaf']! as int,
        inclTaxXaf: tax['inclTaxXaf']! as int,
        vatRateBp: tax['vatRateBp']! as int,
      ),
      openingFloatXaf: json['openingFloatXaf']! as int,
      cashSalesXaf: json['cashSalesXaf']! as int,
      cashRefundsXaf: json['cashRefundsXaf']! as int,
      countedCashXaf: json['countedCashXaf']! as int,
      grandTotalXaf: json['grandTotalXaf']! as int,
      // Absents des Z émis avant la v13 (pas de réception).
      reception: json.containsKey('reception') ? list('reception') : const [],
      receptionCount: json['receptionCount'] as int? ?? 0,
      receptionCashXaf: json['receptionCashXaf'] as int? ?? 0,
    );
  }

  final String number;

  /// Clôture précédente de la série (`null` : première clôture).
  final DateTime? periodStart;
  final DateTime closedAt;
  final String establishment;
  final String? niu;
  final String closedByName;

  /// Tickets payés couverts.
  final int ticketCount;

  /// Ventes TTC des tickets payés (avant remises fidélité).
  final int grossSalesXaf;

  /// Part réglée en points de fidélité.
  final int discountsXaf;

  /// Encaissements par moyen (hors points de fidélité).
  final List<MethodAmount> payments;
  final int creditNoteCount;

  /// Remboursements (avoirs) par moyen.
  final List<MethodAmount> refunds;
  final int cancelledCount;
  final int cancelledXaf;

  /// Ventilation HT / TVA / TTC des ventes nettes.
  final TaxBreakdown tax;
  final int openingFloatXaf;
  final int cashSalesXaf;
  final int cashRefundsXaf;
  final int countedCashXaf;

  /// Grand total perpétuel de la série, cette clôture incluse.
  final int grandTotalXaf;

  /// Encaissements de la réception (acomptes, soldes de séjour) par moyen.
  /// Ce sont des mouvements de caisse, pas des ventes : les tickets mis sur
  /// la chambre sont déjà dans les ventes (moyen « note de chambre »).
  final List<MethodAmount> reception;
  final int receptionCount;
  final int receptionCashXaf;

  int get receptionXaf => reception.fold(0, (s, r) => s + r.amountXaf);

  /// Espèces entrées sur la période : ventes et réception, moins les
  /// remboursements.
  int get netCashInXaf => cashSalesXaf + receptionCashXaf - cashRefundsXaf;

  int get refundsXaf => refunds.fold(0, (s, r) => s + r.amountXaf);

  /// Ventes nettes TTC : ventes moins avoirs.
  int get netSalesXaf => grossSalesXaf - refundsXaf;

  /// Espèces attendues : fond de caisse + ventes + réception −
  /// remboursements espèces.
  int get expectedCashXaf => openingFloatXaf + netCashInXaf;

  /// Écart de caisse : positif = excédent, négatif = manquant.
  int get cashVarianceXaf => countedCashXaf - expectedCashXaf;

  Map<String, Object?> toJson() => {
    'number': number,
    'periodStart': periodStart?.toUtc().toIso8601String(),
    'closedAt': closedAt.toUtc().toIso8601String(),
    'establishment': establishment,
    'niu': niu,
    'closedByName': closedByName,
    'ticketCount': ticketCount,
    'grossSalesXaf': grossSalesXaf,
    'discountsXaf': discountsXaf,
    'payments': [for (final p in payments) p.toJson()],
    'creditNoteCount': creditNoteCount,
    'refunds': [for (final r in refunds) r.toJson()],
    'cancelledCount': cancelledCount,
    'cancelledXaf': cancelledXaf,
    'tax': {
      'exclTaxXaf': tax.exclTaxXaf,
      'vatXaf': tax.vatXaf,
      'inclTaxXaf': tax.inclTaxXaf,
      'vatRateBp': tax.vatRateBp,
    },
    'openingFloatXaf': openingFloatXaf,
    'cashSalesXaf': cashSalesXaf,
    'cashRefundsXaf': cashRefundsXaf,
    'countedCashXaf': countedCashXaf,
    'grandTotalXaf': grandTotalXaf,
    // Seulement s'il y a eu de la réception : un Z sans hôtel garde le
    // même contenu qu'avant la v13.
    if (receptionCount > 0) ...{
      'reception': [for (final r in reception) r.toJson()],
      'receptionCount': receptionCount,
      'receptionCashXaf': receptionCashXaf,
    },
  };
}

/// Calcul des totaux d'une clôture, sans accès à la base.
abstract final class ZReportBuilder {
  static ZReportDocument build({
    required String number,
    required DateTime? periodStart,
    required DateTime closedAt,
    required String establishment,
    required String? niu,
    required String closedByName,
    required List<ZSale> sales,
    required List<ZRefund> refunds,
    required List<int> cancelledAmountsXaf,
    required int vatRateBp,
    required int openingFloatXaf,
    required int countedCashXaf,
    required int previousGrandTotalXaf,
    required String cashLabel,
    List<ZReceptionPayment> reception = const [],
  }) {
    if (openingFloatXaf < 0 || countedCashXaf < 0) {
      throw ArgumentError('Montants de caisse négatifs');
    }
    final byMethod = <String, int>{};
    var discounts = 0;
    for (final sale in sales) {
      for (final (method, amount, isDiscount) in sale.payments) {
        if (isDiscount) {
          discounts += amount;
        } else {
          byMethod.update(method, (v) => v + amount, ifAbsent: () => amount);
        }
      }
    }
    final refundsByMethod = <String, int>{};
    var cashRefunds = 0;
    for (final r in refunds) {
      refundsByMethod.update(
        r.method,
        (v) => v + r.amountXaf,
        ifAbsent: () => r.amountXaf,
      );
      if (r.isCash) cashRefunds += r.amountXaf;
    }
    final receptionByMethod = <String, int>{};
    var receptionCash = 0;
    for (final r in reception) {
      receptionByMethod.update(
        r.method,
        (v) => v + r.amountXaf,
        ifAbsent: () => r.amountXaf,
      );
      if (r.isCash) receptionCash += r.amountXaf;
    }
    List<MethodAmount> sorted(Map<String, int> m) =>
        [for (final e in m.entries) MethodAmount(e.key, e.value)]
          ..sort((a, b) => a.method.compareTo(b.method));
    final gross = sales.fold(0, (s, x) => s + x.totalXaf);
    final refundTotal = refunds.fold(0, (s, r) => s + r.amountXaf);
    final net = gross - refundTotal;
    return ZReportDocument(
      number: number,
      periodStart: periodStart,
      closedAt: closedAt,
      establishment: establishment,
      niu: niu,
      closedByName: closedByName,
      ticketCount: sales.length,
      grossSalesXaf: gross,
      discountsXaf: discounts,
      payments: sorted(byMethod),
      creditNoteCount: refunds.length,
      refunds: sorted(refundsByMethod),
      cancelledCount: cancelledAmountsXaf.length,
      cancelledXaf: cancelledAmountsXaf.fold(0, (s, a) => s + a),
      tax: TaxBreakdown.fromInclTax(net, vatRateBp: vatRateBp),
      openingFloatXaf: openingFloatXaf,
      cashSalesXaf: byMethod[cashLabel] ?? 0,
      cashRefundsXaf: cashRefunds,
      countedCashXaf: countedCashXaf,
      grandTotalXaf: previousGrandTotalXaf + net,
      reception: sorted(receptionByMethod),
      receptionCount: reception.length,
      receptionCashXaf: receptionCash,
    );
  }
}
