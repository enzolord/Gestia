import 'dart:async';
import 'dart:convert';

import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:http/http.dart' as http;

/// Envoi de SMS par l'API SMS d'Orange (developer.orange.com), offre
/// « SMS Cameroun ».
///
/// - Jeton : `POST /oauth/v3/token` (client credentials, valable 1 h),
///   gardé en mémoire et renouvelé une fois si Orange répond 401.
/// - Envoi : `POST /smsmessaging/v1/outbound/tel%3A%2B{expéditeur}/requests`.
/// - Pannes passagères (réseau, 429, 5xx) : le message reste en file.
///   Refus (numéro, nom d'expéditeur, plus de crédit) : échec définitif,
///   que le personnel peut relancer après correction.
class OrangeSmsProvider implements MessagingProvider {
  OrangeSmsProvider({
    required this._config,
    http.Client? client,
    Clock? clock,
    this.baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       _clock = clock ?? const SystemClock();

  static const defaultBaseUrl = 'https://api.orange.com';

  final OrangeSmsConfig _config;
  final http.Client _client;
  final Clock _clock;
  final String baseUrl;
  final Duration timeout;

  String? _token;
  DateTime? _tokenExpiresAt;

  @override
  Future<ProviderResult> send({
    required MessageChannel channel,
    required String to,
    required String body,
  }) async {
    if (channel != MessageChannel.sms) {
      return const ProviderResult.failed(
        'Orange n’envoie que des SMS : choisissez Twilio pour WhatsApp.',
        retryable: false,
      );
    }
    final address = to.startsWith('+') ? to : '+$to';
    final sender = 'tel:+${_config.senderNumber}';
    final payload = jsonEncode({
      'outboundSMSMessageRequest': {
        'address': 'tel:$address',
        'senderAddress': sender,
        if (_config.senderName case final name? when name.trim().isNotEmpty)
          'senderName': name.trim(),
        'outboundSMSTextMessage': {'message': body},
      },
    });
    final uri = Uri.parse(
      '$baseUrl/smsmessaging/v1/outbound/'
      '${Uri.encodeComponent(sender)}/requests',
    );
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final token = await _accessToken(forceRefresh: attempt > 0);
        if (token == null) {
          return const ProviderResult.failed(
            'Identifiants Orange refusés : vérifiez les réglages.',
            retryable: false,
          );
        }
        final response = await _client
            .post(
              uri,
              headers: {
                'Authorization': 'Bearer $token',
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: payload,
            )
            .timeout(timeout);
        if (response.statusCode == 401 && attempt == 0) continue;
        return _result(response);
      }
      return const ProviderResult.failed(
        'Identifiants Orange refusés : vérifiez les réglages.',
        retryable: false,
      );
    } on TimeoutException {
      return const ProviderResult.failed('Orange ne répond pas (délai).');
    } on http.ClientException catch (e) {
      return ProviderResult.failed('Réseau indisponible : ${e.message}');
    }
  }

  /// SMS restants sur le contrat Orange, ou `null` si Orange ne l'indique
  /// pas. Lève [MessagingException] si les identifiants sont refusés.
  Future<int?> remainingUnits() async {
    final token = await _accessToken(forceRefresh: true);
    if (token == null) {
      throw const MessagingException('Identifiants Orange refusés.');
    }
    final response = await _client
        .get(
          Uri.parse('$baseUrl/sms/admin/v1/contracts'),
          headers: {
            'Authorization': 'Bearer $token',
            'Accept': 'application/json',
          },
        )
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw MessagingException(
        'Orange a répondu ${response.statusCode} : '
        '${_errorText(response.body)}',
      );
    }
    return _sumUnits(jsonDecode(response.body));
  }

  Future<String?> _accessToken({required bool forceRefresh}) async {
    final expires = _tokenExpiresAt;
    if (!forceRefresh &&
        _token != null &&
        expires != null &&
        _clock.now().isBefore(expires)) {
      return _token;
    }
    final basic = base64Encode(
      utf8.encode('${_config.clientId.trim()}:${_config.clientSecret.trim()}'),
    );
    final response = await _client
        .post(
          Uri.parse('$baseUrl/oauth/v3/token'),
          headers: {
            'Authorization': 'Basic $basic',
            'Content-Type': 'application/x-www-form-urlencoded',
            'Accept': 'application/json',
          },
          body: 'grant_type=client_credentials',
        )
        .timeout(timeout);
    if (response.statusCode == 400 || response.statusCode == 401) {
      _token = null;
      return null;
    }
    if (response.statusCode != 200) {
      throw http.ClientException(
        'jeton Orange indisponible (${response.statusCode})',
      );
    }
    final data = jsonDecode(response.body);
    if (data is! Map) throw http.ClientException('réponse Orange inattendue');
    final token = data['access_token'];
    if (token is! String || token.isEmpty) {
      throw http.ClientException('réponse Orange inattendue');
    }
    final seconds = int.tryParse('${data['expires_in']}') ?? 3600;
    _token = token;
    // Marge d'une minute pour ne jamais présenter un jeton expiré.
    _tokenExpiresAt = _clock.now().add(Duration(seconds: seconds - 60));
    return token;
  }

  ProviderResult _result(http.Response response) {
    final status = response.statusCode;
    if (status == 200 || status == 201) {
      final resource = _resourceUrl(response.body) ?? '';
      final id = resource.split('/').where((s) => s.isNotEmpty).lastOrNull;
      return ProviderResult.sent('orange:${id ?? 'ok'}');
    }
    final detail = _errorText(response.body);
    if (status == 429 || status >= 500) {
      return ProviderResult.failed('Orange indisponible ($status) : $detail');
    }
    return ProviderResult.failed(
      'Refusé par Orange ($status) : $detail',
      retryable: false,
    );
  }

  static String? _resourceUrl(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        final request = data['outboundSMSMessageRequest'];
        if (request is Map && request['resourceURL'] is String) {
          return request['resourceURL'] as String;
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  /// Texte lisible d'une erreur Orange (`requestError`, `code/message`).
  static String _errorText(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        final requestError = data['requestError'];
        if (requestError is Map) {
          for (final exception in requestError.values) {
            if (exception is Map && exception['text'] != null) {
              final variables = exception['variables'];
              return [
                exception['text'],
                if (variables != null) '$variables',
              ].join(' ');
            }
          }
        }
        final message = data['description'] ?? data['message'];
        if (message != null) return '$message';
      }
    } on FormatException {
      // Corps non JSON : rendu tel quel, tronqué.
    }
    final trimmed = body.trim();
    if (trimmed.isEmpty) return 'sans détail';
    return trimmed.length > 120 ? '${trimmed.substring(0, 120)}…' : trimmed;
  }

  /// Somme des `availableUnits` des contrats SMS, où qu'ils soient.
  static int? _sumUnits(Object? data) {
    int? total;
    void visit(Object? node) {
      if (node is Map) {
        final units = node['availableUnits'];
        if (units != null) {
          final n = int.tryParse('$units');
          if (n != null) total = (total ?? 0) + n;
        }
        node.values.forEach(visit);
      } else if (node is List) {
        node.forEach(visit);
      }
    }

    visit(data);
    return total;
  }
}
