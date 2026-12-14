import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/customers/data/drift_customer_repository.dart';
import 'package:gestia/features/customers/data/message_outbox.dart';
import 'package:gestia/features/customers/data/messaging_config_store.dart';
import 'package:gestia/features/customers/data/mock_messaging_provider.dart';
import 'package:gestia/features/customers/data/orange_sms_provider.dart';
import 'package:gestia/features/customers/data/twilio_messaging_provider.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:gestia/features/payments/presentation/payment_providers.dart';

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

final messagingConfigStoreProvider = Provider<MessagingConfigStore>(
  (ref) => MessagingConfigStore(ref.watch(secretStoreProvider)),
);

/// Fournisseur choisi pour cet appareil (démonstration par défaut).
final messagingBackendProvider =
    AsyncNotifierProvider<MessagingBackendController, MessagingBackend>(
      MessagingBackendController.new,
    );

class MessagingBackendController extends AsyncNotifier<MessagingBackend> {
  @override
  Future<MessagingBackend> build() =>
      ref.watch(messagingConfigStoreProvider).loadBackend();

  Future<void> select(MessagingBackend backend) async {
    await ref.read(messagingConfigStoreProvider).saveBackend(backend);
    state = AsyncData(backend);
  }
}

/// Identifiants Orange de cet appareil, `null` tant qu'ils ne sont pas saisis.
final orangeSmsConfigProvider =
    AsyncNotifierProvider<OrangeSmsConfigController, OrangeSmsConfig?>(
      OrangeSmsConfigController.new,
    );

class OrangeSmsConfigController extends AsyncNotifier<OrangeSmsConfig?> {
  @override
  Future<OrangeSmsConfig?> build() =>
      ref.watch(messagingConfigStoreProvider).loadOrange();

  Future<void> save(OrangeSmsConfig config) async {
    await ref.read(messagingConfigStoreProvider).saveOrange(config);
    state = AsyncData(config);
  }

  Future<void> clear() async {
    await ref.read(messagingConfigStoreProvider).clearOrange();
    state = const AsyncData(null);
  }
}

/// Identifiants Twilio de cet appareil, `null` tant qu'ils ne sont pas saisis.
final twilioConfigProvider =
    AsyncNotifierProvider<TwilioConfigController, TwilioConfig?>(
      TwilioConfigController.new,
    );

class TwilioConfigController extends AsyncNotifier<TwilioConfig?> {
  @override
  Future<TwilioConfig?> build() =>
      ref.watch(messagingConfigStoreProvider).loadTwilio();

  Future<void> save(TwilioConfig config) async {
    await ref.read(messagingConfigStoreProvider).saveTwilio(config);
    state = AsyncData(config);
  }

  Future<void> clear() async {
    await ref.read(messagingConfigStoreProvider).clearTwilio();
    state = const AsyncData(null);
  }
}

/// Fournisseur réellement appliqué : un choix sans identifiants retombe en
/// démonstration, pour ne jamais bloquer la caisse.
final effectiveMessagingBackendProvider = Provider<MessagingBackend>((ref) {
  final backend =
      ref.watch(messagingBackendProvider).value ?? MessagingBackend.demo;
  return switch (backend) {
    MessagingBackend.orange
        when ref.watch(orangeSmsConfigProvider).value == null =>
      MessagingBackend.demo,
    MessagingBackend.twilio
        when ref.watch(twilioConfigProvider).value == null =>
      MessagingBackend.demo,
    _ => backend,
  };
});

/// Fournisseur SMS / WhatsApp de cet appareil.
final messagingProviderProvider = Provider<MessagingProvider>((ref) {
  return switch (ref.watch(effectiveMessagingBackendProvider)) {
    MessagingBackend.demo => MockMessagingProvider(),
    MessagingBackend.orange => OrangeSmsProvider(
      config: ref.watch(orangeSmsConfigProvider).value!,
      clock: ref.watch(clockProvider),
    ),
    MessagingBackend.twilio => TwilioMessagingProvider(
      config: ref.watch(twilioConfigProvider).value!,
    ),
  };
});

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

final failedMessagesProvider = StreamProvider<int>((ref) async* {
  final outbox = await ref.watch(messageOutboxProvider.future);
  yield* outbox.watchFailedCount();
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

/// Remet un message en échec dans la file puis relance l'envoi.
Future<DispatchReport> retryMessage(WidgetRef ref, String id) async {
  final outbox = await ref.read(messageOutboxProvider.future);
  await outbox.retry(id);
  return await outbox.dispatch(ref.read(messagingProviderProvider));
}

/// Envoi automatique de la file toutes les deux minutes, tant que l'app
/// est ouverte : les messages écrits hors ligne partent au retour du
/// réseau, sans action du personnel.
final messageDispatchRunnerProvider = Provider<void>((ref) {
  Future<void> tick() async {
    try {
      final outbox = await ref.read(messageOutboxProvider.future);
      await outbox.dispatch(ref.read(messagingProviderProvider));
    } on Object {
      // L'échec est noté sur chaque message ; la caisse continue.
    }
  }

  final timer = Timer.periodic(const Duration(minutes: 2), (_) => tick());
  ref.onDispose(timer.cancel);
});
