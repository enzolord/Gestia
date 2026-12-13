import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/invoicing/domain/amount_in_words.dart';
import 'package:gestia/features/invoicing/domain/escpos_encoder.dart';
import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:gestia/features/invoicing/domain/invoice_pdf.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';

InvoiceDocument sample({TaxRegime regime = TaxRegime.simplified}) {
  const total = 11500;
  return InvoiceDocument(
    number: 'FC1-000001',
    issuedAt: DateTime.utc(2026, 12, 13, 12, 30),
    ticketNumber: 'C1-0042',
    seller: InvoiceSeller(
      legalName: 'Chez Mama SARL',
      tradeName: 'Chez Mama',
      niu: 'M012345678901A',
      rccm: 'RC/DLA/2025/B/1234',
      address: 'Rue de la Joie, Akwa',
      city: 'Douala',
      taxRegime: regime,
    ),
    customerName: 'Société Alpha',
    customerNiu: 'P098765432109Z',
    staffName: 'Awa',
    lines: const [
      InvoiceLine(name: 'Ndolé crevettes', quantity: 2, unitPriceXaf: 4500),
      InvoiceLine(name: 'Jus de foléré', quantity: 1, unitPriceXaf: 2500),
    ],
    payments: const [InvoicePayment(method: 'Espèces', amountXaf: total)],
    tax: TaxBreakdown.fromInclTax(
      total,
      vatRateBp: regime.collectsVat ? cameroonVatRateBp : 0,
    ),
  );
}

void main() {
  group('montant en lettres', () {
    final cases = {
      0: 'zéro',
      1: 'un',
      21: 'vingt et un',
      71: 'soixante et onze',
      80: 'quatre-vingts',
      81: 'quatre-vingt-un',
      99: 'quatre-vingt-dix-neuf',
      200: 'deux cents',
      250: 'deux cent cinquante',
      1000: 'mille',
      15500: 'quinze mille cinq cents',
      200000: 'deux cent mille',
      1000000: 'un million',
      2300450: 'deux millions trois cent mille quatre cent cinquante',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      test('$key', () => expect(frenchNumberInWords(key), value));
    }
  });

  test('ventile le TTC en HT et TVA 19,25 % sans écart d’arrondi', () {
    final tax = TaxBreakdown.fromInclTax(11500, vatRateBp: cameroonVatRateBp);
    expect(tax.exclTaxXaf, 9644);
    expect(tax.vatXaf, 1856);
    expect(tax.exclTaxXaf + tax.vatXaf, 11500);
    expect(tax.rateLabel, '19,25 %');
    final none = TaxBreakdown.fromInclTax(11500, vatRateBp: 0);
    expect(none.vatXaf, 0);
    expect(none.exclTaxXaf, 11500);
  });

  test('le contenu fait un aller-retour JSON', () {
    final doc = sample();
    final copy = InvoiceDocument.fromJson(doc.toJson());
    expect(copy.toJson(), doc.toJson());
  });

  test('le ticket thermique porte les mentions obligatoires', () {
    final lines = ThermalInvoiceLayout.render(sample(), contentHash: 'a' * 64);
    final text = lines.join('\n');
    final flat = lines.map((l) => l.trim()).join(' ').toLowerCase();
    expect(flat, contains('onze mille cinq cents'));
    expect(lines.every((l) => l.length <= 32), isTrue);
    for (final mention in [
      'Chez Mama SARL',
      'NIU M012345678901A',
      'RCCM RC/DLA/2025/B/1234',
      'FACTURE N° FC1-000001',
      'Ticket : C1-0042',
      'NIU client : P098765432109Z',
      'Total HT',
      'TVA 19,25 %',
      'TOTAL TTC',
      'Espèces',
      'Empreinte : aaaaaaaaaaaaaaaa',
    ]) {
      expect(text, contains(mention));
    }
  });

  test('sans TVA, le ticket le dit', () {
    final text = ThermalInvoiceLayout.render(
      sample(regime: TaxRegime.flat),
      contentHash: 'b' * 64,
      width: 48,
    ).join('\n');
    expect(text, contains('TVA non applicable'));
  });

  test('ESC/POS : initialisation, texte ASCII, coupe', () {
    final bytes = EscPosEncoder.encode(['Ndolé à 4 500 FCFA']);
    expect(bytes.sublist(0, 2), [0x1B, 0x40]);
    expect(String.fromCharCodes(bytes.sublist(2, 20)), 'Ndole a 4 500 FCFA');
    expect(bytes.sublist(bytes.length - 4), [0x1D, 0x56, 0x42, 0x00]);
    expect(bytes.every((b) => b < 0x80), isTrue);
  });

  test('produit un PDF', () async {
    final bytes = await InvoicePdf.build(sample(), contentHash: 'c' * 64);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
  });
}
