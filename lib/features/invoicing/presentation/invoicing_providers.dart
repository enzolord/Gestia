import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/invoicing/data/drift_credit_note_repository.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/e_invoicing.dart';

final invoiceRepositoryProvider = FutureProvider<DriftInvoiceRepository>((
  ref,
) async {
  return DriftInvoiceRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

/// Plateforme DGI : en attente de l'arrêté d'application. Remplacer ce
/// provider par l'intégration agréée le moment venu.
final eInvoicingGatewayProvider = Provider<EInvoicingGateway>(
  (ref) => const PendingRegulationGateway(),
);

final businessProfileProvider = StreamProvider<BusinessProfileRow?>((
  ref,
) async* {
  final repository = await ref.watch(invoiceRepositoryProvider.future);
  yield* repository.watchProfile();
});

final invoiceableOrdersProvider = StreamProvider<List<InvoiceableOrder>>((
  ref,
) async* {
  final repository = await ref.watch(invoiceRepositoryProvider.future);
  yield* repository.watchInvoiceableOrders();
});

final issuedInvoicesProvider = StreamProvider<List<IssuedInvoice>>((
  ref,
) async* {
  final repository = await ref.watch(invoiceRepositoryProvider.future);
  yield* repository.watchInvoices();
});

/// Facture d'un séjour, `null` tant qu'il n'est pas facturé.
final StreamProviderFamily<IssuedInvoice?, String> stayInvoiceProvider =
    StreamProvider.family<IssuedInvoice?, String>((ref, reservationId) async* {
      final repository = await ref.watch(invoiceRepositoryProvider.future);
      yield* repository.watchStayInvoice(reservationId);
    });

final creditNoteRepositoryProvider = FutureProvider<DriftCreditNoteRepository>((
  ref,
) async {
  return DriftCreditNoteRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final creditNotesProvider = StreamProvider<List<IssuedCreditNote>>((
  ref,
) async* {
  final repository = await ref.watch(creditNoteRepositoryProvider.future);
  yield* repository.watchCreditNotes();
});
