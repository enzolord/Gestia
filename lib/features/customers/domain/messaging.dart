import 'package:meta/meta.dart';

/// Canal d'envoi. Stocké par nom.
enum MessageChannel { sms, whatsapp }

/// Finalité du message, qui décide du consentement requis.
enum MessagePurpose {
  /// Lié à un achat du client (reçu, solde de points) : intérêt légitime.
  transactional,

  /// Promotion, relance : exige le consentement marketing du client.
  marketing,
}

/// État d'un message de la file d'attente.
enum MessageStatus { queued, sent, failed }

/// Message refusé avant même d'entrer dans la file.
@immutable
class MessagingException implements Exception {
  const MessagingException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Réponse d'un fournisseur SMS / WhatsApp.
@immutable
class ProviderResult {
  const ProviderResult.sent(String this.providerMessageId)
    : error = null,
      retryable = false;

  const ProviderResult.failed(String this.error, {this.retryable = true})
    : providerMessageId = null;

  final String? providerMessageId;
  final String? error;

  /// `true` pour une panne passagère (réseau...) : le message reste en file.
  final bool retryable;

  bool get isSent => providerMessageId != null;
}

/// Fournisseur d'envoi (agrégateur SMS, WhatsApp Business...). Les vraies
/// intégrations implémentent cette interface ; aucune clé n'est dans le
/// code.
abstract interface class MessagingProvider {
  Future<ProviderResult> send({
    required MessageChannel channel,
    required String to,
    required String body,
  });
}

/// Message de la file, tel que la fiche client l'affiche.
@immutable
class OutboundMessage {
  const OutboundMessage({
    required this.id,
    required this.customerId,
    required this.channel,
    required this.purpose,
    required this.phone,
    required this.body,
    required this.status,
    required this.attempts,
    required this.createdAt,
    this.lastError,
    this.sentAt,
  });

  final String id;
  final String customerId;
  final MessageChannel channel;
  final MessagePurpose purpose;
  final String phone;
  final String body;
  final MessageStatus status;
  final int attempts;
  final DateTime createdAt;
  final String? lastError;
  final DateTime? sentAt;
}

/// Bilan d'un passage sur la file d'attente.
@immutable
class DispatchReport {
  const DispatchReport({this.sent = 0, this.failed = 0, this.remaining = 0});

  final int sent;

  /// Abandonnés définitivement (erreur non récupérable ou trop d'essais).
  final int failed;

  /// Toujours en file (fournisseur injoignable).
  final int remaining;
}
