import 'package:gestia/features/customers/domain/messaging.dart';

/// Message reçu par [MockMessagingProvider].
typedef MockDelivery = ({MessageChannel channel, String to, String body});

/// Fournisseur factice : n'envoie rien, garde les messages en mémoire.
///
/// Sert en développement et dans les tests tant qu'aucun agrégateur
/// SMS / WhatsApp n'est branché. [online] à `false` simule une coupure.
class MockMessagingProvider implements MessagingProvider {
  MockMessagingProvider({this.online = true});

  bool online;
  final deliveries = <MockDelivery>[];

  @override
  Future<ProviderResult> send({
    required MessageChannel channel,
    required String to,
    required String body,
  }) async {
    if (!online) {
      return const ProviderResult.failed('Fournisseur injoignable (simulé).');
    }
    deliveries.add((channel: channel, to: to, body: body));
    return ProviderResult.sent('mock-${deliveries.length}');
  }
}
