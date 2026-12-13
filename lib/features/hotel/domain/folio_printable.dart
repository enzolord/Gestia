import 'package:gestia/core/printing/printable.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/hotel/domain/folio.dart';
import 'package:gestia/features/pos/domain/payment_method_label.dart';

/// Note de séjour imprimable (ticket thermique ou PDF) : hébergement,
/// consommations mises sur la chambre, paiements et solde.
abstract final class FolioPrintable {
  static PrintableDocument of(Folio folio, {required List<String> header}) {
    final r = folio.reservation;
    String day(DateTime d) =>
        '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/${d.year}';
    return PrintableDocument(
      title: 'NOTE DE SÉJOUR ${r.reference}',
      header: header,
      sections: [
        PrintSection([
          PrintRow('Client', r.guestName),
          PrintRow('Chambre', r.roomNumber),
          PrintRow('Arrivée', day(r.stay.arrival)),
          PrintRow('Départ', day(r.stay.departure)),
        ]),
        PrintSection(title: 'Prestations', [
          for (final c in folio.charges)
            PrintRow(c.label, formatXaf(c.amountXaf)),
          PrintRow('Total', formatXaf(folio.totalXaf), true),
        ]),
        PrintSection(title: 'Paiements', [
          if (folio.payments.isEmpty) const PrintRow('Aucun paiement'),
          for (final p in folio.payments)
            PrintRow(
              '${day(p.createdAt)} ${p.method.label}',
              formatXaf(p.amountXaf),
            ),
          PrintRow(
            folio.balanceXaf < 0 ? 'À rendre' : 'Reste à payer',
            formatXaf(folio.balanceXaf.abs()),
            true,
          ),
        ]),
      ],
      footer: const ['Merci de votre séjour'],
    );
  }
}
