import 'dart:async';
import 'dart:convert';

import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:http/http.dart' as http;

/// Envoi de SMS et de WhatsApp par l'API Messages de Twilio
/// (`POST /2010-04-01/Accounts/{sid}/Messages.json`, authentification
/// Basic `sid:token`).
///
/// WhatsApp : hors de la fenêtre de 24 h après un message du client, Meta
/// n'accepte que des modèles approuvés ; Twilio refuse alors le texte
/// libre (échec définitif, motif affiché sur la fiche client).
class TwilioMessagingProvider implements MessagingProvider {
  TwilioMessagingProvider({
    required this._config,
    http.Client? client,
    this.baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  static const defaultBaseUrl = 'https://api.twilio.com';

  final TwilioConfig _config;
  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  @override
  Future<ProviderResult> send({
    required MessageChannel channel,
    required String to,
    required String body,
  }) async {
    final address = to.startsWith('+') ? to : '+$to';
    final String? from;
    final String recipient;
    switch (channel) {
      case MessageChannel.sms:
        from = _config.smsFrom?.trim();
        recipient = address;
      case MessageChannel.whatsapp:
        final number = _config.whatsappFrom?.trim();
        from = number == null || number.isEmpty ? null : 'whatsapp:$number';
        recipient = 'whatsapp:$address';
    }
    if (from == null || from.isEmpty) {
      return ProviderResult.failed(
        channel == MessageChannel.sms
            ? 'Aucun expéditeur SMS Twilio configuré.'
            : 'Aucun numéro WhatsApp Twilio configuré.',
        retryable: false,
      );
    }
    final sid = _config.accountSid.trim();
    final basic = base64Encode(utf8.encode('$sid:${_config.authToken.trim()}'));
    try {
      final response = await _client
          .post(
            Uri.parse('$baseUrl/2010-04-01/Accounts/$sid/Messages.json'),
            headers: {
              'Authorization': 'Basic $basic',
              'Accept': 'application/json',
            },
            body: {'To': recipient, 'From': from, 'Body': body},
          )
          .timeout(timeout);
      return _result(response);
    } on TimeoutException {
      return const ProviderResult.failed('Twilio ne répond pas (délai).');
    } on http.ClientException catch (e) {
      return ProviderResult.failed('Réseau indisponible : ${e.message}');
    }
  }

  static ProviderResult _result(http.Response response) {
    final status = response.statusCode;
    Map<Object?, Object?>? data;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) data = decoded;
    } on FormatException {
      data = null;
    }
    if (status == 200 || status == 201) {
      final sid = data?['sid'];
      return ProviderResult.sent('twilio:${sid is String ? sid : 'ok'}');
    }
    final code = data?['code'];
    final message = data?['message'] ?? 'sans détail';
    final detail = code == null ? '$message' : '$message (code $code)';
    if (status == 429 || status >= 500) {
      return ProviderResult.failed('Twilio indisponible ($status) : $detail');
    }
    if (status == 401) {
      return const ProviderResult.failed(
        'Identifiants Twilio refusés : vérifiez les réglages.',
        retryable: false,
      );
    }
    return ProviderResult.failed(
      'Refusé par Twilio ($status) : $detail',
      retryable: false,
    );
  }
}
