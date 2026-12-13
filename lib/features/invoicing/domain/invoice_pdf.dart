import 'dart:typed_data';

import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Facture au format A4 (PDF), avec toutes les mentions obligatoires.
///
/// `regular` et `bold` : polices TrueType (Inter, embarquée) pour les
/// accents ; sans elles, la police PDF standard est utilisée.
abstract final class InvoicePdf {
  static Future<Uint8List> build(
    InvoiceDocument d, {
    required String contentHash,
    pw.Font? regular,
    pw.Font? bold,
  }) {
    final theme = regular == null
        ? null
        : pw.ThemeData.withFont(base: regular, bold: bold ?? regular);
    final doc = pw.Document(
      title: InvoiceMentions.title(d),
      author: d.seller.legalName,
      creator: 'Gestia',
      theme: theme,
    );
    final s = d.seller;
    const small = pw.TextStyle(fontSize: 9);
    const strong = pw.TextStyle(fontWeight: pw.FontWeight.bold);
    pw.Widget amountRow(String label, int amount, {bool emphasis = false}) =>
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(label, style: emphasis ? strong : null),
            pw.Text(formatXaf(amount), style: emphasis ? strong : null),
          ],
        );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(InvoiceMentions.fingerprint(contentHash), style: small),
            pw.Text(
              'Page ${context.pageNumber}/${context.pagesCount}',
              style: small,
            ),
          ],
        ),
        build: (context) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    s.tradeName ?? s.legalName,
                    style: const pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (s.tradeName != null) pw.Text(s.legalName),
                  pw.Text(s.address),
                  pw.Text(s.city),
                  if (s.phone != null) pw.Text('Tél. ${s.phone}'),
                  pw.Text('NIU : ${s.niu}'),
                  if (s.rccm != null) pw.Text('RCCM : ${s.rccm}'),
                  if (s.taxCenter != null)
                    pw.Text('Centre des impôts : ${s.taxCenter}'),
                  pw.Text('Régime fiscal : ${s.taxRegime.label}'),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    InvoiceMentions.title(d),
                    style: const pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text('Date : ${InvoiceMentions.date(d.issuedAt)}'),
                  pw.Text('Ticket : ${d.ticketNumber}'),
                  if (d.staffName != null)
                    pw.Text('Servi par : ${d.staffName}'),
                ],
              ),
            ],
          ),
          if (d.customerName != null || d.customerNiu != null) ...[
            pw.SizedBox(height: 16),
            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Client', style: strong),
                  if (d.customerName != null) pw.Text(d.customerName!),
                  if (d.customerNiu != null) pw.Text('NIU : ${d.customerNiu}'),
                ],
              ),
            ),
          ],
          pw.SizedBox(height: 20),
          pw.TableHelper.fromTextArray(
            headers: ['Désignation', 'Qté', 'P.U. TTC', 'Montant TTC'],
            data: [
              for (final l in d.lines)
                [
                  l.name,
                  '${l.quantity}',
                  formatXaf(l.unitPriceXaf, withCurrency: false),
                  formatXaf(l.totalXaf, withCurrency: false),
                ],
            ],
            headerStyle: strong,
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellAlignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
          pw.SizedBox(height: 12),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.SizedBox(
              width: 240,
              child: pw.Column(
                children: [
                  amountRow('Total HT', d.tax.exclTaxXaf),
                  amountRow(InvoiceMentions.vatLine(d), d.tax.vatXaf),
                  pw.Divider(),
                  amountRow('Total TTC', d.tax.inclTaxXaf, emphasis: true),
                ],
              ),
            ),
          ),
          pw.SizedBox(height: 12),
          pw.Text('Règlement', style: strong),
          for (final p in d.payments)
            pw.Text('${p.method} : ${formatXaf(p.amountXaf)}'),
          pw.SizedBox(height: 16),
          pw.Text(InvoiceMentions.amountInWords(d)),
        ],
      ),
    );
    return doc.save();
  }
}
