import 'package:meta/meta.dart';

/// Fournisseur qui envoie réellement les SMS / WhatsApp de cet appareil.
enum MessagingBackend {
  /// Rien ne part : démonstration et formation.
  demo('Démonstration', 'Aucun message réel : pour former le personnel.'),

  /// API SMS d'Orange Cameroun (developer.orange.com) : SMS vers tous les
  /// opérateurs camerounais, payés par packs. SMS uniquement.
  orange(
    'Orange SMS (Cameroun)',
    'SMS vers tous les réseaux, packs achetés sur developer.orange.com.',
  ),

  /// Twilio : SMS international et WhatsApp Business.
  twilio('Twilio (SMS et WhatsApp)', 'SMS et WhatsApp, payé à l’usage.');

  MessagingBackend(this.label, this.description);

  final String label;
  final String description;
}

String _mask(String secret) {
  final tail = secret.length > 4 ? secret.substring(secret.length - 4) : '';
  return '••••$tail';
}

/// Réglages de l'API SMS d'Orange.
///
/// L'identifiant et le secret de l'application Orange ne sont jamais dans
/// le code ni synchronisés : ils sont saisis sur l'appareil et rangés dans
/// son coffre sécurisé.
@immutable
class OrangeSmsConfig {
  const OrangeSmsConfig({
    required this.clientId,
    required this.clientSecret,
    this.senderNumber = defaultSenderNumber,
    this.senderName,
  });

  /// Numéro d'émission fixé par Orange pour le Cameroun (`tel:+2370000`).
  static const defaultSenderNumber = '2370000';

  final String clientId;
  final String clientSecret;

  /// Chiffres seuls, sans `+`.
  final String senderNumber;

  /// Nom d'expéditeur validé par Orange (11 caractères maximum).
  final String? senderName;

  static String? validateCredential(String value) =>
      RegExp(r'^[A-Za-z0-9_\-]{8,}$').hasMatch(value.trim())
      ? null
      : 'Valeur attendue : celle de « My Apps » sur developer.orange.com.';

  static String? validateSenderNumber(String value) =>
      RegExp(r'^\d{4,15}$').hasMatch(value.trim())
      ? null
      : 'Chiffres seuls, sans + (2370000 pour le Cameroun).';

  static String? validateSenderName(String value) {
    final name = value.trim();
    if (name.isEmpty) return null;
    return RegExp(r'^[A-Za-z0-9 ]{1,11}$').hasMatch(name)
        ? null
        : '11 lettres, chiffres ou espaces au plus.';
  }

  String get maskedSecret => _mask(clientSecret);
}

/// Réglages Twilio (SMS et WhatsApp).
@immutable
class TwilioConfig {
  const TwilioConfig({
    required this.accountSid,
    required this.authToken,
    this.smsFrom,
    this.whatsappFrom,
  });

  final String accountSid;
  final String authToken;

  /// Numéro (E.164) ou nom d'expéditeur alphanumérique pour les SMS.
  final String? smsFrom;

  /// Numéro WhatsApp Business (E.164), sans le préfixe `whatsapp:`.
  final String? whatsappFrom;

  static String? validateSid(String value) =>
      RegExp(r'^AC[0-9a-fA-F]{32}$').hasMatch(value.trim())
      ? null
      : 'Account SID attendu : AC suivi de 32 caractères.';

  static String? validateToken(String value) =>
      RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value.trim())
      ? null
      : 'Auth Token attendu : 32 caractères.';

  static String? validateSmsFrom(String value) {
    final v = value.trim();
    if (v.isEmpty) return null;
    return RegExp(r'^(\+\d{8,15}|[A-Za-z0-9 ]{1,11})$').hasMatch(v)
        ? null
        : 'Numéro +… ou nom de 11 caractères au plus.';
  }

  static String? validateWhatsappFrom(String value) {
    final v = value.trim();
    if (v.isEmpty) return null;
    return RegExp(r'^\+\d{8,15}$').hasMatch(v) ? null : 'Numéro attendu : +…';
  }

  String get maskedToken => _mask(authToken);
}
