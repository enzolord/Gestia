import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ui/empty_state.dart';
import 'package:gestia/core/ui/money.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/credit_note_printable.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';
import 'package:gestia/features/invoicing/domain/invoice_pdf.dart';
import 'package:gestia/features/invoicing/domain/invoice_text.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/invoicing/presentation/credit_note_dialog.dart';
import 'package:gestia/features/invoicing/presentation/export/invoice_file_saver.dart';
import 'package:gestia/features/invoicing/presentation/invoicing_providers.dart';
import 'package:gestia/features/invoicing/presentation/printable_preview_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

/// Factures : identité fiscale, tickets à facturer, factures émises.
class InvoicesTab extends ConsumerWidget {
  const InvoicesTab({super.key});

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<String?> Function(DriftInvoiceRepository r) action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final message = await action(
        await ref.read(invoiceRepositoryProvider.future),
      );
      if (message != null) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    } on InvoicingException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(businessProfileProvider).value;
    final toInvoice = ref.watch(invoiceableOrdersProvider).value ?? const [];
    final issued = ref.watch(issuedInvoicesProvider).value ?? const [];
    final credits = ref.watch(creditNotesProvider).value ?? const [];
    final queued = issued
        .where((i) => i.status == EInvoiceStatus.queued)
        .length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.storefront),
            title: Text(
              profile?.legalName ?? 'Identité de l’établissement à compléter',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              profile == null
                  ? 'Raison sociale, NIU, adresse et régime fiscal sont '
                        'obligatoires sur chaque facture.'
                  : 'NIU ${profile.niu} · ${profile.taxRegime.label}',
            ),
            trailing: TextButton(
              key: const Key('profile-edit'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => BusinessProfileDialog(initial: profile),
              ),
              child: Text(profile == null ? 'Renseigner' : 'Modifier'),
            ),
          ),
        ),
        if (queued > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('$queued facture(s) en attente de transmission DGI'),
                OutlinedButton.icon(
                  onPressed: () => _run(context, ref, (r) async {
                    final accepted = await r.submitPending(
                      ref.read(eInvoicingGatewayProvider),
                    );
                    return accepted == 0
                        ? 'Plateforme DGI indisponible : les factures restent '
                              'en file d’attente.'
                        : '$accepted facture(s) transmise(s).';
                  }),
                  icon: const Icon(Icons.send),
                  label: const Text('Transmettre'),
                ),
              ],
            ),
          ),
        const _Title('Tickets payés à facturer'),
        if (toInvoice.isEmpty) const Text('Aucun ticket payé en attente.'),
        for (final o in toInvoice)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Ticket ${o.ticketNumber}'),
            subtitle: Text(
              [InvoiceMentions.date(o.closedAt), ?o.customerName].join(' · '),
            ),
            trailing: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(formatXaf(o.totalXaf)),
                FilledButton(
                  key: Key('invoice-${o.ticketNumber}'),
                  onPressed: () async {
                    final customer = await showDialog<(String, String)>(
                      context: context,
                      builder: (_) =>
                          InvoiceCustomerDialog(initialName: o.customerName),
                    );
                    if (customer == null || !context.mounted) return;
                    await _run(context, ref, (r) async {
                      final row = await r.issue(
                        o.orderId,
                        customerName: customer.$1,
                        customerNiu: customer.$2,
                      );
                      return 'Facture ${row.number} émise.';
                    });
                  },
                  child: const Text('Facturer'),
                ),
              ],
            ),
          ),
        const _Title('Factures émises'),
        if (issued.isEmpty)
          const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Aucune facture émise.',
            message:
                'Chaque facture reçoit un numéro continu et ne peut plus '
                'être modifiée ni supprimée.',
          ),
        for (final i in issued)
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => InvoicePreviewDialog(invoice: i),
            ),
            leading: const Icon(Icons.description_outlined),
            title: Text(
              i.row.number,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                InvoiceMentions.date(i.row.issuedAt),
                i.document.sourceLine.replaceFirst(' : ', ' '),
                ?i.document.customerName,
                'DGI : ${i.status?.label ?? 'autre appareil'}',
              ].join(' · '),
            ),
            trailing: Text(
              formatXaf(i.row.totalInclTaxXaf),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        if (credits.isNotEmpty) const _Title('Avoirs émis'),
        for (final c in credits)
          ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => PrintablePreviewDialog(
                document: CreditNotePrintable.of(
                  c.document,
                  contentHash: c.row.contentHash,
                ),
                fileName: '${c.row.number}.pdf',
                author: c.document.seller.legalName,
              ),
            ),
            leading: const Icon(Icons.undo),
            title: Text(
              c.row.number,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              [
                InvoiceMentions.date(c.row.issuedAt),
                'Facture ${c.document.invoiceNumber}',
                c.document.refundMethod,
                c.row.reason,
              ].join(' · '),
            ),
            trailing: Text(
              '-${formatXaf(c.row.totalInclTaxXaf)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
    ),
  );
}

/// Client facturé (nom et NIU facultatifs, utiles pour une entreprise).
/// Client et NIU facultatifs, avant d'émettre une facture.
class InvoiceCustomerDialog extends StatefulWidget {
  const InvoiceCustomerDialog({this.initialName, super.key});

  final String? initialName;

  @override
  State<InvoiceCustomerDialog> createState() => _InvoiceCustomerDialogState();
}

class _InvoiceCustomerDialogState extends State<InvoiceCustomerDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  final _niu = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _niu.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Émettre la facture'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Client (facultatif)'),
        ),
        TextField(
          controller: _niu,
          decoration: const InputDecoration(
            labelText: 'NIU du client (entreprise)',
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Une facture émise ne peut plus être modifiée ni supprimée.',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Annuler'),
      ),
      FilledButton(
        key: const Key('invoice-confirm'),
        onPressed: () => Navigator.of(context).pop((_name.text, _niu.text)),
        child: const Text('Émettre'),
      ),
    ],
  );
}

/// Saisie de l'identité légale (mentions obligatoires).
class BusinessProfileDialog extends ConsumerStatefulWidget {
  const BusinessProfileDialog({this.initial, super.key});

  final BusinessProfileRow? initial;

  @override
  ConsumerState<BusinessProfileDialog> createState() =>
      _BusinessProfileDialogState();
}

class _BusinessProfileDialogState extends ConsumerState<BusinessProfileDialog> {
  late final Map<String, TextEditingController> _fields = {
    'legalName': TextEditingController(text: widget.initial?.legalName),
    'tradeName': TextEditingController(text: widget.initial?.tradeName),
    'niu': TextEditingController(text: widget.initial?.niu),
    'rccm': TextEditingController(text: widget.initial?.rccm),
    'address': TextEditingController(text: widget.initial?.address),
    'city': TextEditingController(text: widget.initial?.city),
    'phone': TextEditingController(text: widget.initial?.phone),
    'taxCenter': TextEditingController(text: widget.initial?.taxCenter),
  };
  late TaxRegime _regime = widget.initial?.taxRegime ?? TaxRegime.simplified;
  String? _error;

  static const _labels = {
    'legalName': 'Raison sociale *',
    'tradeName': 'Enseigne',
    'niu': 'NIU *',
    'rccm': 'RCCM',
    'address': 'Adresse *',
    'city': 'Ville *',
    'phone': 'Téléphone',
    'taxCenter': 'Centre des impôts',
  };

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final f = _fields.map((k, c) => MapEntry(k, c.text));
    try {
      final repository = await ref.read(invoiceRepositoryProvider.future);
      await repository.saveProfile(
        BusinessProfileInput(
          legalName: f['legalName']!,
          tradeName: f['tradeName'],
          niu: f['niu']!,
          rccm: f['rccm'],
          address: f['address']!,
          city: f['city']!,
          phone: f['phone'],
          taxRegime: _regime,
          taxCenter: f['taxCenter'],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } on InvoicingException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AlertDialog(
      title: const Text('Identité de l’établissement'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final MapEntry(:key, :value) in _fields.entries)
                TextField(
                  key: Key('profile-$key'),
                  controller: value,
                  decoration: InputDecoration(labelText: _labels[key]),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<TaxRegime>(
                initialValue: _regime,
                decoration: const InputDecoration(labelText: 'Régime fiscal'),
                items: [
                  for (final r in TaxRegime.values)
                    DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (r) => setState(() => _regime = r ?? _regime),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: TextStyle(color: GestiaPalette.of(context).dangerFg),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const Key('profile-save'),
          onPressed: _save,
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

/// Aperçu au format ticket thermique, export PDF.
class InvoicePreviewDialog extends StatelessWidget {
  const InvoicePreviewDialog({required this.invoice, super.key});

  final IssuedInvoice invoice;

  Future<void> _exportPdf(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final regular = pw.Font.ttf(
        await rootBundle.load('assets/fonts/inter/Inter-Regular.ttf'),
      );
      final bold = pw.Font.ttf(
        await rootBundle.load('assets/fonts/inter/Inter-Bold.ttf'),
      );
      final bytes = await InvoicePdf.build(
        invoice.document,
        contentHash: invoice.row.contentHash,
        regular: regular,
        bold: bold,
      );
      final path = await saveInvoicePdf('${invoice.row.number}.pdf', bytes);
      messenger.showSnackBar(SnackBar(content: Text('PDF enregistré : $path')));
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = ThermalInvoiceLayout.render(
      invoice.document,
      contentHash: invoice.row.contentHash,
    );
    return AlertDialog(
      title: Text(invoice.row.number),
      content: SingleChildScrollView(
        child: SelectableText(
          lines.join('\n'),
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
        // Facture de séjour : pas encore d'avoir (voir ADR 0010).
        if (invoice.row.orderId != null)
          OutlinedButton.icon(
            key: const Key('credit-note'),
            onPressed: () {
              Navigator.of(context).pop();
              showDialog<void>(
                context: context,
                builder: (_) => CreditNoteDialog(invoice: invoice),
              );
            },
            icon: const Icon(Icons.undo),
            label: const Text('Émettre un avoir'),
          ),
        FilledButton.icon(
          onPressed: () => _exportPdf(context),
          icon: const Icon(Icons.picture_as_pdf),
          label: const Text('Exporter en PDF'),
        ),
      ],
    );
  }
}
