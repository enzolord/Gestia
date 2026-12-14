import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';

/// Réglages de messagerie rangés dans le coffre sécurisé de l'appareil.
/// Rien n'est écrit en base ni synchronisé : chaque appareil qui envoie
/// des messages a ses propres identifiants.
class MessagingConfigStore {
  const MessagingConfigStore(this._secrets);

  final SecretStore _secrets;

  static const _backend = 'messaging.backend';
  static const _orangeId = 'messaging.orange.client_id';
  static const _orangeSecret = 'messaging.orange.client_secret';
  static const _orangeSender = 'messaging.orange.sender_number';
  static const _orangeName = 'messaging.orange.sender_name';
  static const _twilioSid = 'messaging.twilio.account_sid';
  static const _twilioToken = 'messaging.twilio.auth_token';
  static const _twilioSms = 'messaging.twilio.sms_from';
  static const _twilioWhatsapp = 'messaging.twilio.whatsapp_from';

  Future<MessagingBackend> loadBackend() async {
    final saved = await _secrets.read(_backend);
    for (final backend in MessagingBackend.values) {
      if (backend.name == saved) return backend;
    }
    return MessagingBackend.demo;
  }

  Future<void> saveBackend(MessagingBackend backend) =>
      _secrets.write(_backend, backend.name);

  Future<OrangeSmsConfig?> loadOrange() async {
    final id = await _secrets.read(_orangeId);
    final secret = await _secrets.read(_orangeSecret);
    if (id == null || id.isEmpty || secret == null || secret.isEmpty) {
      return null;
    }
    final sender = await _secrets.read(_orangeSender);
    final name = await _secrets.read(_orangeName);
    return OrangeSmsConfig(
      clientId: id,
      clientSecret: secret,
      senderNumber: sender == null || sender.isEmpty
          ? OrangeSmsConfig.defaultSenderNumber
          : sender,
      senderName: name == null || name.isEmpty ? null : name,
    );
  }

  Future<void> saveOrange(OrangeSmsConfig config) async {
    await _secrets.write(_orangeId, config.clientId.trim());
    await _secrets.write(_orangeSecret, config.clientSecret.trim());
    await _secrets.write(_orangeSender, config.senderNumber.trim());
    await _writeOptional(_orangeName, config.senderName);
  }

  Future<void> clearOrange() async {
    for (final key in [_orangeId, _orangeSecret, _orangeSender, _orangeName]) {
      await _secrets.delete(key);
    }
  }

  Future<TwilioConfig?> loadTwilio() async {
    final sid = await _secrets.read(_twilioSid);
    final token = await _secrets.read(_twilioToken);
    if (sid == null || sid.isEmpty || token == null || token.isEmpty) {
      return null;
    }
    final sms = await _secrets.read(_twilioSms);
    final whatsapp = await _secrets.read(_twilioWhatsapp);
    return TwilioConfig(
      accountSid: sid,
      authToken: token,
      smsFrom: sms == null || sms.isEmpty ? null : sms,
      whatsappFrom: whatsapp == null || whatsapp.isEmpty ? null : whatsapp,
    );
  }

  Future<void> saveTwilio(TwilioConfig config) async {
    await _secrets.write(_twilioSid, config.accountSid.trim());
    await _secrets.write(_twilioToken, config.authToken.trim());
    await _writeOptional(_twilioSms, config.smsFrom);
    await _writeOptional(_twilioWhatsapp, config.whatsappFrom);
  }

  Future<void> clearTwilio() async {
    for (final key in [_twilioSid, _twilioToken, _twilioSms, _twilioWhatsapp]) {
      await _secrets.delete(key);
    }
  }

  Future<void> _writeOptional(String key, String? value) async {
    final v = value?.trim() ?? '';
    if (v.isEmpty) {
      await _secrets.delete(key);
    } else {
      await _secrets.write(key, v);
    }
  }
}
