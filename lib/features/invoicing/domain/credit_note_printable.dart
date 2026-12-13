import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/invoicing/domain/amount_in_words.dart';
import 'package:gestia/features/invoicing/domain/credit_note_document.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';

/// Mise en forme imprimable d'un avoir (ticket thermique ou PDF).
abstract final class CreditNotePrintable {
  static PrintableDocument of(
    CreditNoteDocument d, {
    required String contentHash,
  }) {
    final s = d.seller;
    final words = frenchNumberInWords(d.tax.inclTaxXaf);
    return PrintableDocument(
      title: 'AVOIR N° ${d.number}',
      header: [
        s.tradeName ?? s.legalName,
        if (s.tradeName != null) s.legalName,
        s.address,
        s.city,
        'NIU ${s.niu}',
        if (s.rccm != null) 'RCCM ${s.rccm}',
        'Régime : ${s.taxRegime.label}',
      ],
      sections: [
        PrintSection([
          PrintRow('Date : ${InvoiceMentions.date(d.issuedAt)}'),
          PrintRow('Facture corrigée : ${d.invoiceNumber}'),
          PrintRow('Ticket : ${d.ticketNumber}'),
          if (d.customerName != null) PrintRow('Client : ${d.customerName}'),
          if (d.customerNiu != null) PrintRow('NIU client : ${d.customerNiu}'),
          PrintRow('Motif : ${d.reason}'),
          PrintRow('Autorisé par : ${d.authorizedByName}'),
        ]),
        PrintSection(title: 'Articles repris', [
          for (final l in d.lines)
            PrintRow(
              '${l.quantity} x ${l.name}',
              formatXaf(l.totalXaf, withCurrency: false),
            ),
          if (d.restocked) const PrintRow('Articles remis en stock'),
        ]),
        PrintSection([
          PrintRow('Total HT', formatXaf(d.tax.exclTaxXaf)),
          PrintRow(
            d.tax.vatRateBp == 0
                ? 'TVA non applicable'
                : 'TVA ${d.tax.rateLabel}',
            formatXaf(d.tax.vatXaf),
          ),
          PrintRow('TOTAL AVOIR TTC', formatXaf(d.tax.inclTaxXaf), true),
          PrintRow('Remboursé : ${d.refundMethod}'),
          PrintRow(
            'Arrêté le présent avoir à la somme de '
            '${words[0].toUpperCase()}${words.substring(1)} '
            '(${formatXaf(d.tax.inclTaxXaf)}) TTC.',
          ),
        ]),
      ],
      footer: [InvoiceMentions.fingerprint(contentHash)],
    );
  }
}
