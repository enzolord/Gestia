import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/data/message_outbox.dart';
import 'package:gestia/features/customers/data/mock_messaging_provider.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';

final customerRepositoryProvider = FutureProvider<CustomerRepository>((
  ref,
) async {
  return DriftCustomerRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

/// Règles du programme de fidélité (valeurs par défaut en V1).
final loyaltyProgramProvider = Provider<LoyaltyProgram>(
  (ref) => const LoyaltyProgram(),
);

/// Clients filtrés par nom ou numéro.
final StreamProviderFamily<List<Customer>, String> customerSearchProvider =
    StreamProvider.family<List<Customer>, String>((ref, query) async* {
      final repository = await ref.watch(customerRepositoryProvider.future);
      yield* repository.watchAll(query: query);
    });

final StreamProviderFamily<Customer?, String> customerProvider =
    StreamProvider.family<Customer?, String>((ref, id) async* {
      final repository = await ref.watch(customerRepositoryProvider.future);
      yield* repository.watchCustomer(id);
    });

final StreamProviderFamily<List<CustomerTicket>, String>
customerTicketsProvider = StreamProvider.family<List<CustomerTicket>, String>((
  ref,
  id,
) async* {
  final repository = await ref.watch(customerRepositoryProvider.future);
  yield* repository.watchTickets(id);
});

final StreamProviderFamily<List<LoyaltyEntry>, String> customerLoyaltyProvider =
    StreamProvider.family<List<LoyaltyEntry>, String>((ref, id) async* {
      final repository = await ref.watch(customerRepositoryProvider.future);
      yield* repository.watchLoyalty(id);
    });

// --- Messagerie ------------------------------------------------------------

/// Fournisseur SMS / WhatsApp. Factice tant qu'aucun agrégateur n'est
/// configuré : remplacer ce provider par la vraie intégration.
final messagingProviderProvider = Provider<MessagingProvider>(
  (ref) => MockMessagingProvider(),
);

final messageOutboxProvider = FutureProvider<MessageOutbox>((ref) async {
  return MessageOutbox(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final pendingMessagesProvider = StreamProvider<int>((ref) async* {
  final outbox = await ref.watch(messageOutboxProvider.future);
  yield* outbox.watchPendingCount();
});

final StreamProviderFamily<List<OutboundMessage>, String>
customerMessagesProvider = StreamProvider.family<List<OutboundMessage>, String>(
  (ref, id) async* {
    final outbox = await ref.watch(messageOutboxProvider.future);
    yield* outbox.watchForCustomer(id);
  },
);

/// Envoie la file d'attente avec le fournisseur configuré.
Future<DispatchReport> dispatchMessages(WidgetRef ref) async {
  final outbox = await ref.read(messageOutboxProvider.future);
  return await outbox.dispatch(ref.read(messagingProviderProvider));
}
