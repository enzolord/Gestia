import 'dart:typed_data';

import 'package:gestia/core/printing/printable.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Rendu A4 d'un [PrintableDocument]. `regular` et `bold` : polices
/// TrueType pour les accents (police PDF standard sinon).
abstract final class PrintablePdf {
  static Future<Uint8List> build(
    PrintableDocument d, {
    required String author,
    pw.Font? regular,
    pw.Font? bold,
  }) {
    final doc = pw.Document(
      title: d.title,
      author: author,
      creator: 'Gestia',
      theme: regular == null
          ? null
          : pw.ThemeData.withFont(base: regular, bold: bold ?? regular),
    );
    const strong = pw.TextStyle(fontWeight: pw.FontWeight.bold);
    const small = pw.TextStyle(fontSize: 9);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(d.footer.join(' · '), style: small),
            pw.Text(
              'Page ${context.pageNumber}/${context.pagesCount}',
              style: small,
            ),
          ],
        ),
        build: (context) => [
          for (final (i, line) in d.header.indexed)
            pw.Text(
              line,
              style: i == 0
                  ? const pw.TextStyle(
                      fontSize: 18,
                      fontWeight: pw.FontWeight.bold,
                    )
                  : null,
            ),
          pw.SizedBox(height: 16),
          pw.Text(
            d.title,
            style: const pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          for (final section in d.sections) ...[
            pw.SizedBox(height: 12),
            if (section.title != null) pw.Text(section.title!, style: strong),
            pw.Divider(color: PdfColors.grey400),
            for (final row in section.rows)
              if (row.value == null)
                pw.Text(row.label)
              else
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        row.label,
                        style: row.emphasis ? strong : null,
                      ),
                    ),
                    pw.Text(row.value!, style: row.emphasis ? strong : null),
                  ],
                ),
          ],
        ],
      ),
    );
    return doc.save();
  }
}
