import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/invoicing/domain/amount_in_words.dart';
import 'package:gestia/features/invoicing/domain/invoice_document.dart';

/// Mentions communes au PDF et au ticket thermique.
abstract final class InvoiceMentions {
  static String title(InvoiceDocument d) => 'FACTURE N° ${d.number}';

  static String date(DateTime utc) {
    final l = utc.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:'
        '${two(l.minute)}';
  }

  /// « Arrêtée la présente facture à la somme de ... francs CFA TTC. »
  static String amountInWords(InvoiceDocument d) {
    final words = frenchNumberInWords(d.tax.inclTaxXaf);
    final capitalized = words[0].toUpperCase() + words.substring(1);
    return 'Arrêtée la présente facture à la somme de $capitalized '
        '(${formatXaf(d.tax.inclTaxXaf)}) TTC.';
  }

  static String vatLine(InvoiceDocument d) => d.seller.taxRegime.collectsVat
      ? 'TVA ${d.tax.rateLabel}'
      : 'TVA non applicable (${d.seller.taxRegime.label})';

  /// Début de l'empreinte, imprimé pour vérification.
  static String fingerprint(String contentHash) =>
      'Empreinte : ${contentHash.substring(0, 16)}';
}

/// Mise en page texte à largeur fixe (imprimantes thermiques 58 ou 80 mm).
abstract final class ThermalInvoiceLayout {
  /// 32 colonnes pour 58 mm, 48 pour 80 mm.
  static List<String> render(
    InvoiceDocument d, {
    required String contentHash,
    int width = 32,
  }) {
    final out = <String>[];
    void center(String text) {
      for (final line in _wrap(text, width)) {
        final pad = (width - line.length) ~/ 2;
        out.add('${' ' * pad}$line');
      }
    }

    void wrap(String text) => out.addAll(_wrap(text, width));

    void pair(String left, String right) {
      final space = width - right.length - 1;
      final lines = _wrap(left, space < 8 ? width : space);
      for (var i = 0; i < lines.length - 1; i++) {
        out.add(lines[i]);
      }
      final last = lines.last;
      out.add(
        last.length + right.length + 1 <= width
            ? '${last.padRight(width - right.length)}$right'
            : '$last\n${right.padLeft(width)}',
      );
    }

    final rule = '-' * width;
    final s = d.seller;
    center(s.tradeName ?? s.legalName);
    if (s.tradeName != null) center(s.legalName);
    center(s.address);
    center(s.city);
    if (s.phone != null) center('Tél. ${s.phone}');
    center('NIU ${s.niu}');
    if (s.rccm != null) center('RCCM ${s.rccm}');
    if (s.taxCenter != null) center('CDI ${s.taxCenter}');
    center('Régime : ${s.taxRegime.label}');
    out.add(rule);
    center(InvoiceMentions.title(d));
    wrap('Date : ${InvoiceMentions.date(d.issuedAt)}');
    wrap('Ticket : ${d.ticketNumber}');
    if (d.staffName != null) wrap('Servi par : ${d.staffName}');
    if (d.customerName != null) wrap('Client : ${d.customerName}');
    if (d.customerNiu != null) wrap('NIU client : ${d.customerNiu}');
    out.add(rule);
    for (final l in d.lines) {
      pair(
        '${l.quantity} x ${l.name}',
        formatXaf(l.totalXaf, withCurrency: false),
      );
      if (l.quantity > 1) {
        wrap('   à ${formatXaf(l.unitPriceXaf, withCurrency: false)}');
      }
    }
    out.add(rule);
    pair('Total HT', formatXaf(d.tax.exclTaxXaf));
    pair(InvoiceMentions.vatLine(d), formatXaf(d.tax.vatXaf));
    pair('TOTAL TTC', formatXaf(d.tax.inclTaxXaf));
    out.add(rule);
    for (final p in d.payments) {
      pair(p.method, formatXaf(p.amountXaf));
    }
    out.add(rule);
    wrap(InvoiceMentions.amountInWords(d));
    out.add('');
    center(InvoiceMentions.fingerprint(contentHash));
    center('Merci de votre visite');
    return out.expand((l) => l.split('\n')).toList();
  }

  static List<String> _wrap(String text, int width) {
    final words = text.split(' ');
    final lines = <String>[];
    var current = '';
    for (var word in words) {
      while (word.length > width) {
        if (current.isNotEmpty) {
          lines.add(current);
          current = '';
        }
        lines.add(word.substring(0, width));
        word = word.substring(width);
      }
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= width) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
      }
    }
    lines.add(current);
    return lines;
  }
}
