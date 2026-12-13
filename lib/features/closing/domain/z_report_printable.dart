import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/closing/domain/z_report.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';

/// Mise en forme imprimable d'un rapport Z (ticket thermique ou PDF).
abstract final class ZReportPrintable {
  static PrintableDocument of(
    ZReportDocument d, {
    required String contentHash,
  }) {
    String xaf(int v) => formatXaf(v);
    final start = d.periodStart;
    return PrintableDocument(
      title: 'RAPPORT Z N° ${d.number}',
      header: [d.establishment, if (d.niu != null) 'NIU ${d.niu}'],
      sections: [
        PrintSection([
          PrintRow(
            'Du ${start == null ? 'début' : InvoiceMentions.date(start)} '
            'au ${InvoiceMentions.date(d.closedAt)}',
          ),
          PrintRow('Clôturé par ${d.closedByName}'),
        ]),
        PrintSection(title: 'Ventes', [
          PrintRow('Tickets payés', '${d.ticketCount}'),
          PrintRow('Ventes TTC', xaf(d.grossSalesXaf)),
          PrintRow('dont remises fidélité', xaf(d.discountsXaf)),
          PrintRow('Avoirs (${d.creditNoteCount})', '-${xaf(d.refundsXaf)}'),
          PrintRow('Ventes nettes TTC', xaf(d.netSalesXaf), true),
          PrintRow('Total HT', xaf(d.tax.exclTaxXaf)),
          PrintRow(
            d.tax.vatRateBp == 0
                ? 'TVA non applicable'
                : 'TVA ${d.tax.rateLabel}',
            xaf(d.tax.vatXaf),
          ),
        ]),
        PrintSection(title: 'Encaissements', [
          if (d.payments.isEmpty) const PrintRow('Aucun encaissement'),
          for (final p in d.payments) PrintRow(p.method, xaf(p.amountXaf)),
        ]),
        if (d.receptionCount > 0)
          PrintSection(title: 'Réception (hôtel)', [
            PrintRow('Paiements de séjour', '${d.receptionCount}'),
            for (final r in d.reception) PrintRow(r.method, xaf(r.amountXaf)),
            PrintRow('Total réception', xaf(d.receptionXaf), true),
          ]),
        if (d.refunds.isNotEmpty)
          PrintSection(title: 'Remboursements', [
            for (final r in d.refunds)
              PrintRow(r.method, '-${xaf(r.amountXaf)}'),
          ]),
        PrintSection(title: 'Annulations', [
          PrintRow('Tickets annulés', '${d.cancelledCount}'),
          PrintRow('Montant annulé', xaf(d.cancelledXaf)),
        ]),
        PrintSection(title: 'Caisse espèces', [
          PrintRow('Fond de caisse', xaf(d.openingFloatXaf)),
          PrintRow('Ventes espèces', xaf(d.cashSalesXaf)),
          if (d.receptionCount > 0)
            PrintRow('Réception espèces', xaf(d.receptionCashXaf)),
          PrintRow('Remboursements espèces', '-${xaf(d.cashRefundsXaf)}'),
          PrintRow('Attendu', xaf(d.expectedCashXaf), true),
          PrintRow('Compté', xaf(d.countedCashXaf), true),
          PrintRow(
            d.cashVarianceXaf < 0 ? 'Manquant' : 'Écart',
            xaf(d.cashVarianceXaf),
            true,
          ),
        ]),
        PrintSection([PrintRow('Grand total perpétuel', xaf(d.grandTotalXaf))]),
      ],
      footer: [
        InvoiceMentions.fingerprint(contentHash),
        'Document inaltérable',
      ],
    );
  }
}
