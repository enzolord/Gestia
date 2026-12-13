import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/printing/printable_pdf.dart';
import 'package:gestia/features/closing/domain/z_report.dart';
import 'package:gestia/features/closing/domain/z_report_printable.dart';

void main() {
  ZReportDocument build({int counted = 14000}) => ZReportBuilder.build(
    number: 'ZC1-000003',
    periodStart: DateTime.utc(2026, 12, 12, 22),
    closedAt: DateTime.utc(2026, 12, 13, 22),
    establishment: 'Chez Mama',
    niu: 'M012345678901A',
    closedByName: 'Awa',
    sales: const [
      ZSale(
        totalXaf: 10000,
        payments: [('Espèces', 8000, false), ('Points fidélité', 2000, true)],
      ),
      ZSale(totalXaf: 6000, payments: [('Orange Money', 6000, false)]),
    ],
    refunds: const [ZRefund(method: 'Espèces', amountXaf: 1000, isCash: true)],
    cancelledAmountsXaf: const [2500],
    vatRateBp: 1925,
    openingFloatXaf: 5000,
    countedCashXaf: counted,
    previousGrandTotalXaf: 100000,
    cashLabel: 'Espèces',
  );

  test('totaux du Z : remises, avoirs, TVA, caisse, grand total', () {
    final d = build();
    expect(d.grossSalesXaf, 16000);
    expect(d.discountsXaf, 2000);
    expect(d.refundsXaf, 1000);
    expect(d.netSalesXaf, 15000);
    expect(d.tax.exclTaxXaf + d.tax.vatXaf, 15000);
    expect(d.expectedCashXaf, 5000 + 8000 - 1000);
    expect(d.cashVarianceXaf, 2000);
    expect(build(counted: 11500).cashVarianceXaf, -500);
    expect(d.grandTotalXaf, 115000);
    expect(d.payments.map((p) => p.method), ['Espèces', 'Orange Money']);
    expect(ZReportDocument.fromJson(d.toJson()).toJson(), d.toJson());
  });

  test('ticket thermique sur 32 colonnes et PDF', () async {
    final printable = ZReportPrintable.of(build(), contentHash: 'a' * 64);
    final lines = ThermalLayout.render(printable);
    expect(lines.every((l) => l.length <= 32), isTrue);
    expect(lines.join('\n'), contains('RAPPORT Z N° ZC1-000003'));
    final pdf = await PrintablePdf.build(printable, author: 'Chez Mama');
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });
}
