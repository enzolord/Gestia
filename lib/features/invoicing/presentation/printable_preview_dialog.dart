import 'package:flutter/services.dart';
import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/printing/printable_pdf.dart';
import 'package:gestia/features/invoicing/presentation/export/invoice_file_saver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

/// Aperçu ticket thermique d'un document de caisse (avoir, rapport Z),
/// avec export PDF.
class PrintablePreviewDialog extends StatelessWidget {
  const PrintablePreviewDialog({
    required this.document,
    required this.fileName,
    required this.author,
    super.key,
  });

  final PrintableDocument document;
  final String fileName;
  final String author;

  Future<void> _exportPdf(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await PrintablePdf.build(
        document,
        author: author,
        regular: pw.Font.ttf(
          await rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'),
        ),
        bold: pw.Font.ttf(
          await rootBundle.load('assets/fonts/inter/Inter-Bold.ttf'),
        ),
      );
      final path = await saveInvoicePdf(fileName, bytes);
      messenger.showSnackBar(SnackBar(content: Text('PDF enregistré : $path')));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(document.title),
    content: SingleChildScrollView(
      child: SelectableText(
        ThermalLayout.render(document).join('\n'),
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Fermer'),
      ),
      FilledButton.icon(
        onPressed: () => _exportPdf(context),
        icon: const Icon(Icons.picture_as_pdf),
        label: const Text('Exporter en PDF'),
      ),
    ],
  );
}
