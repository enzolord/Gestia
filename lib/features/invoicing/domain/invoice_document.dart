import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:meta/meta.dart';

/// Ventilation HT / TVA / TTC d'un montant TTC (prix affichés TTC en
/// restauration). Arrondi au franc ; HT + TVA = TTC exactement.
@immutable
class TaxBreakdown {
  const TaxBreakdown({
    required this.exclTaxXaf,
    required this.vatXaf,
    required this.inclTaxXaf,
    required this.vatRateBp,
  });

  factory TaxBreakdown.fromInclTax(int inclTaxXaf, {required int vatRateBp}) {
    if (vatRateBp == 0) {
      return TaxBreakdown(
        exclTaxXaf: inclTaxXaf,
        vatXaf: 0,
        inclTaxXaf: inclTaxXaf,
        vatRateBp: 0,
      );
    }
    final divisor = 10000 + vatRateBp;
    final excl = (inclTaxXaf * 10000 + divisor ~/ 2) ~/ divisor;
    return TaxBreakdown(
      exclTaxXaf: excl,
      vatXaf: inclTaxXaf - excl,
      inclTaxXaf: inclTaxXaf,
      vatRateBp: vatRateBp,
    );
  }

  final int exclTaxXaf;
  final int vatXaf;
  final int inclTaxXaf;
  final int vatRateBp;

  /// Taux lisible : `19,25 %`.
  String get rateLabel {
    final whole = vatRateBp ~/ 100;
    final cents = vatRateBp % 100;
    return cents == 0
        ? '$whole %'
        : '$whole,${cents.toString().padLeft(2, '0')} %';
  }
}

/// Vendeur, tel qu'imprimé sur la facture.
@immutable
class InvoiceSeller {
  const InvoiceSeller({
    required this.legalName,
    required this.niu,
    required this.address,
    required this.city,
    required this.taxRegime,
    this.tradeName,
    this.rccm,
    this.phone,
    this.taxCenter,
  });

  factory InvoiceSeller.fromJson(Map<String, Object?> json) => InvoiceSeller(
    legalName: json['legalName']! as String,
    tradeName: json['tradeName'] as String?,
    niu: json['niu']! as String,
    rccm: json['rccm'] as String?,
    address: json['address']! as String,
    city: json['city']! as String,
    phone: json['phone'] as String?,
    taxRegime: TaxRegime.values.byName(json['taxRegime']! as String),
    taxCenter: json['taxCenter'] as String?,
  );

  final String legalName;
  final String? tradeName;
  final String niu;
  final String? rccm;
  final String address;
  final String city;
  final String? phone;
  final TaxRegime taxRegime;
  final String? taxCenter;

  Map<String, Object?> toJson() => {
    'legalName': legalName,
    'tradeName': tradeName,
    'niu': niu,
    'rccm': rccm,
    'address': address,
    'city': city,
    'phone': phone,
    'taxRegime': taxRegime.name,
    'taxCenter': taxCenter,
  };
}

@immutable
class InvoiceLine {
  const InvoiceLine({
    required this.name,
    required this.quantity,
    required this.unitPriceXaf,
  });

  factory InvoiceLine.fromJson(Map<String, Object?> json) => InvoiceLine(
    name: json['name']! as String,
    quantity: json['quantity']! as int,
    unitPriceXaf: json['unitPriceXaf']! as int,
  );

  final String name;
  final int quantity;

  /// Prix unitaire TTC.
  final int unitPriceXaf;

  int get totalXaf => quantity * unitPriceXaf;

  Map<String, Object?> toJson() => {
    'name': name,
    'quantity': quantity,
    'unitPriceXaf': unitPriceXaf,
  };
}

@immutable
class InvoicePayment {
  const InvoicePayment({required this.method, required this.amountXaf});

  factory InvoicePayment.fromJson(Map<String, Object?> json) => InvoicePayment(
    method: json['method']! as String,
    amountXaf: json['amountXaf']! as int,
  );

  /// Libellé lisible du moyen de paiement.
  final String method;
  final int amountXaf;

  Map<String, Object?> toJson() => {'method': method, 'amountXaf': amountXaf};
}

/// Contenu complet et figé d'une facture : seule source pour l'impression,
/// le PDF et la transmission à la DGI.
@immutable
class InvoiceDocument {
  const InvoiceDocument({
    required this.number,
    required this.issuedAt,
    required this.ticketNumber,
    required this.seller,
    required this.lines,
    required this.payments,
    required this.tax,
    this.customerName,
    this.customerNiu,
    this.staffName,
  });

  factory InvoiceDocument.fromJson(Map<String, Object?> json) {
    List<Map<String, Object?>> list(String key) => [
      for (final e in json[key]! as List) (e as Map).cast<String, Object?>(),
    ];
    final tax = (json['tax']! as Map).cast<String, Object?>();
    return InvoiceDocument(
      number: json['number']! as String,
      issuedAt: DateTime.parse(json['issuedAt']! as String),
      ticketNumber: json['ticketNumber']! as String,
      seller: InvoiceSeller.fromJson(
        (json['seller']! as Map).cast<String, Object?>(),
      ),
      customerName: json['customerName'] as String?,
      customerNiu: json['customerNiu'] as String?,
      staffName: json['staffName'] as String?,
      lines: list('lines').map(InvoiceLine.fromJson).toList(),
      payments: list('payments').map(InvoicePayment.fromJson).toList(),
      tax: TaxBreakdown(
        exclTaxXaf: tax['exclTaxXaf']! as int,
        vatXaf: tax['vatXaf']! as int,
        inclTaxXaf: tax['inclTaxXaf']! as int,
        vatRateBp: tax['vatRateBp']! as int,
      ),
    );
  }

  final String number;
  final DateTime issuedAt;
  final String ticketNumber;
  final InvoiceSeller seller;
  final String? customerName;
  final String? customerNiu;
  final String? staffName;
  final List<InvoiceLine> lines;
  final List<InvoicePayment> payments;
  final TaxBreakdown tax;

  Map<String, Object?> toJson() => {
    'number': number,
    'issuedAt': issuedAt.toUtc().toIso8601String(),
    'ticketNumber': ticketNumber,
    'seller': seller.toJson(),
    'customerName': customerName,
    'customerNiu': customerNiu,
    'staffName': staffName,
    'lines': [for (final l in lines) l.toJson()],
    'payments': [for (final p in payments) p.toJson()],
    'tax': {
      'exclTaxXaf': tax.exclTaxXaf,
      'vatXaf': tax.vatXaf,
      'inclTaxXaf': tax.inclTaxXaf,
      'vatRateBp': tax.vatRateBp,
    },
  };
}
