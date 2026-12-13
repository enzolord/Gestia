import 'package:gestia/features/invoicing/domain/invoice_document.dart';
import 'package:meta/meta.dart';

/// Ligne remboursée : position de la ligne dans la facture d'origine et
/// quantité reprise (au plus la quantité facturée, avoirs précédents
/// déduits).
@immutable
class CreditNoteLine {
  const CreditNoteLine({
    required this.invoiceLineIndex,
    required this.name,
    required this.quantity,
    required this.unitPriceXaf,
  });

  factory CreditNoteLine.fromJson(Map<String, Object?> json) => CreditNoteLine(
    invoiceLineIndex: json['invoiceLineIndex']! as int,
    name: json['name']! as String,
    quantity: json['quantity']! as int,
    unitPriceXaf: json['unitPriceXaf']! as int,
  );

  final int invoiceLineIndex;
  final String name;
  final int quantity;

  /// Prix unitaire TTC, celui de la facture.
  final int unitPriceXaf;

  int get totalXaf => quantity * unitPriceXaf;

  Map<String, Object?> toJson() => {
    'invoiceLineIndex': invoiceLineIndex,
    'name': name,
    'quantity': quantity,
    'unitPriceXaf': unitPriceXaf,
  };
}

/// Contenu complet et figé d'un avoir, seule source pour l'impression et
/// le PDF. Reprend vendeur et client de la facture corrigée.
@immutable
class CreditNoteDocument {
  const CreditNoteDocument({
    required this.number,
    required this.issuedAt,
    required this.invoiceNumber,
    required this.ticketNumber,
    required this.seller,
    required this.reason,
    required this.refundMethod,
    required this.authorizedByName,
    required this.restocked,
    required this.lines,
    required this.tax,
    this.customerName,
    this.customerNiu,
  });

  factory CreditNoteDocument.fromJson(Map<String, Object?> json) {
    final tax = (json['tax']! as Map).cast<String, Object?>();
    return CreditNoteDocument(
      number: json['number']! as String,
      issuedAt: DateTime.parse(json['issuedAt']! as String),
      invoiceNumber: json['invoiceNumber']! as String,
      ticketNumber: json['ticketNumber']! as String,
      seller: InvoiceSeller.fromJson(
        (json['seller']! as Map).cast<String, Object?>(),
      ),
      customerName: json['customerName'] as String?,
      customerNiu: json['customerNiu'] as String?,
      reason: json['reason']! as String,
      refundMethod: json['refundMethod']! as String,
      authorizedByName: json['authorizedByName']! as String,
      restocked: json['restocked']! as bool,
      lines: [
        for (final e in json['lines']! as List)
          CreditNoteLine.fromJson((e as Map).cast<String, Object?>()),
      ],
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

  /// Facture corrigée (ex. `FC1-000042`).
  final String invoiceNumber;
  final String ticketNumber;
  final InvoiceSeller seller;
  final String? customerName;
  final String? customerNiu;
  final String reason;

  /// Libellé lisible du moyen de remboursement.
  final String refundMethod;
  final String authorizedByName;
  final bool restocked;
  final List<CreditNoteLine> lines;
  final TaxBreakdown tax;

  Map<String, Object?> toJson() => {
    'number': number,
    'issuedAt': issuedAt.toUtc().toIso8601String(),
    'invoiceNumber': invoiceNumber,
    'ticketNumber': ticketNumber,
    'seller': seller.toJson(),
    'customerName': customerName,
    'customerNiu': customerNiu,
    'reason': reason,
    'refundMethod': refundMethod,
    'authorizedByName': authorizedByName,
    'restocked': restocked,
    'lines': [for (final l in lines) l.toJson()],
    'tax': {
      'exclTaxXaf': tax.exclTaxXaf,
      'vatXaf': tax.vatXaf,
      'inclTaxXaf': tax.inclTaxXaf,
      'vatRateBp': tax.vatRateBp,
    },
  };
}

/// Quantités encore remboursables par ligne de facture, avoirs déjà émis
/// déduits.
Map<int, int> remainingCreditableQuantities(
  InvoiceDocument invoice,
  Iterable<CreditNoteDocument> previous,
) {
  final remaining = {for (final (i, l) in invoice.lines.indexed) i: l.quantity};
  for (final note in previous) {
    for (final l in note.lines) {
      remaining.update(l.invoiceLineIndex, (q) => q - l.quantity);
    }
  }
  return remaining;
}
