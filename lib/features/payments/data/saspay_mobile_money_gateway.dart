import 'dart:async';
import 'dart:convert';

import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/saspay_config.dart';
import 'package:http/http.dart' as http;

/// Encaissement Orange Money et MTN MoMo par l'agrégateur SasPay
/// (https://docs.saspay.me).
///
/// - Demande au client : `POST /payments/softpay/` (push sur le téléphone),
///   avec l'identifiant Gestia comme `Idempotency-Key` ; l'identifiant
///   SasPay renvoyé sert de référence.
/// - Suivi : `GET /payments/{id}/verify/`, interrogé par la caisse. Les
///   webhooks SasPay exigent une URL publique, qu'une caisse hors ligne n'a
///   pas : le rapprochement par interrogation les remplace.
/// - Référence saisie hors ligne : recherchée dans `GET /transactions/`.
///   Introuvable chez SasPay (paiement USSD fait sur le compte marchand
///   Orange/MTN du restaurant, hors SasPay), elle reste « à vérifier » au
///   lieu d'être rejetée à tort.
class SasPayMobileMoneyGateway implements MobileMoneyGateway {
  SasPayMobileMoneyGateway({
    required this._config,
    http.Client? client,
    this.baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  static const defaultBaseUrl = 'https://api.saspay.me/api/v1';

  final SasPayConfig _config;
  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  static String networkCode(MobileMoneyOperator operator) => switch (operator) {
    MobileMoneyOperator.orangeMoney => 'orange_cm',
    MobileMoneyOperator.mtnMomo => 'mtn_cm',
  };

  @override
  Future<String> requestPayment({
    required MobileMoneyOperator operator,
    required String phone,
    required int amountXaf,
    required String externalId,
    required String description,
  }) async {
    final data = await _send(
      'POST',
      '/payments/softpay/',
      idempotencyKey: externalId,
      body: {
        'amount': '$amountXaf',
        'currency': 'XAF',
        'country': 'CM',
        'network': networkCode(operator),
        'description': description,
        'fee_charge_mode': _config.feeMode.apiValue,
        'customer': {
          'email': _config.contactEmail,
          'first_name': 'Client',
          'last_name': 'Gestia',
          'phone': phone,
        },
        'metadata': {'gestia_transaction_id': externalId},
      },
    );
    final id = data['id'];
    if (id is! String || id.isEmpty) {
      throw const MobileMoneyUnavailable('Réponse SasPay inattendue.');
    }
    final checkoutUrl = data['checkout_url'];
    if (checkoutUrl is String && checkoutUrl.isNotEmpty) {
      // Le réseau exige une page de paiement : pas de push possible depuis
      // la caisse. Le client paie alors par USSD (référence du SMS).
      throw const MobileMoneyRequestRefused(
        'ce réseau demande une page de paiement SasPay ; faites payer par '
        'USSD et saisissez la référence.',
      );
    }
    return id;
  }

  @override
  Future<GatewayStatus> status({
    required MobileMoneyOperator operator,
    required String providerReference,
  }) async {
    final Map<String, dynamic> data;
    try {
      data = await _send(
        'GET',
        '/payments/${Uri.encodeComponent(providerReference)}/verify/',
      );
    } on MobileMoneyRequestRefused catch (e) {
      return GatewayStatus.failed(e.message);
    }
    return _toStatus(data['status'], data['failure_reason']);
  }

  @override
  Future<GatewayStatus> verifyReference({
    required MobileMoneyOperator operator,
    required String reference,
    required int amountXaf,
  }) async {
    final Map<String, dynamic> data;
    try {
      data = await _send(
        'GET',
        '/transactions/',
        query: {'search': reference, 'page_size': '20'},
      );
    } on MobileMoneyRequestRefused {
      return const GatewayStatus.pending();
    }
    final results = data['results'];
    final matches = <Map<String, dynamic>>[
      if (results is List)
        for (final item in results)
          if (item is Map<String, dynamic> && _matches(item, reference)) item,
    ];
    if (matches.isEmpty) {
      // Pas un paiement passé par SasPay : contrôle sur le relevé marchand.
      return const GatewayStatus.pending();
    }
    final tx = matches.first;
    final outcome = _toStatus(tx['status'], null);
    if (outcome.outcome != GatewayOutcome.successful) return outcome;
    final paid = _requestedAmount(tx);
    if (paid != null && paid != amountXaf) {
      return GatewayStatus.failed(
        'Montant reçu ($paid FCFA) différent du ticket.',
      );
    }
    if (tx['currency'] case final String c when c != 'XAF') {
      return GatewayStatus.failed('Devise $c inattendue.');
    }
    return const GatewayStatus.successful();
  }

  static bool _matches(Map<String, dynamic> tx, String reference) {
    final direction = '${tx['flow_direction'] ?? ''}'.toLowerCase();
    if (direction.contains('out')) return false;
    final wanted = reference.trim().toUpperCase();
    for (final field in const [
      'reference',
      'external_reference',
      'gateway_reference',
      'id',
    ]) {
      final value = tx[field];
      if (value is String && value.trim().toUpperCase() == wanted) return true;
    }
    return false;
  }

  static int? _requestedAmount(Map<String, dynamic> tx) {
    final amounts = tx['amounts'];
    final raw = amounts is Map ? amounts['requested'] : tx['requested_amount'];
    final value = raw is num ? raw : num.tryParse('${raw ?? ''}');
    return value?.round();
  }

  static GatewayStatus _toStatus(Object? status, Object? reason) =>
      switch ('$status'.toUpperCase()) {
        'SUCCESS' || 'SUCCESSFUL' => const GatewayStatus.successful(),
        'FAILED' => GatewayStatus.failed(
          reason is String && reason.isNotEmpty
              ? reason
              : 'Paiement refusé ou non validé par le client.',
        ),
        'CANCELLED' => const GatewayStatus.failed('Paiement annulé.'),
        _ => const GatewayStatus.pending(),
      };

  /// Appelle l'API et renvoie `data` (l'enveloppe `success/data/error` est
  /// retirée si présente).
  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    String? idempotencyKey,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final request = http.Request(method, uri)
      ..headers.addAll({
        'Authorization': 'Bearer ${_config.secretKey}',
        'Accept': 'application/json',
        'Idempotency-Key': ?idempotencyKey,
      });
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const MobileMoneyUnavailable('SasPay ne répond pas.');
    } on http.ClientException {
      throw const MobileMoneyUnavailable('Pas de connexion à SasPay.');
    }
    final decoded = _decode(response.body);
    final code = response.statusCode;
    if (code >= 200 && code < 300) {
      final data = decoded['data'];
      return data is Map<String, dynamic> ? data : decoded;
    }
    if (code == 429 || code >= 500 || code == 409) {
      // Limite de débit, panne, ou même demande encore en cours : réessayer.
      throw MobileMoneyUnavailable('SasPay indisponible ($code).');
    }
    if (code == 401) {
      throw const MobileMoneyRequestRefused(
        'clé SasPay refusée, vérifiez les réglages de la caisse.',
      );
    }
    throw MobileMoneyRequestRefused(_errorMessage(decoded, code));
  }

  static Map<String, dynamic> _decode(String body) {
    if (body.isEmpty) return const {};
    try {
      final value = jsonDecode(body);
      return value is Map<String, dynamic> ? value : const {};
    } on FormatException {
      return const {};
    }
  }

  static String _errorMessage(Map<String, dynamic> body, int code) {
    final error = body['error'];
    if (error is Map) {
      final message = error['message'];
      if (message is String && message.isNotEmpty) return message;
      // Erreur de validation : un message par champ.
      final fields = error.values
          .expand((v) => v is List ? v : [v])
          .whereType<String>()
          .join(' ');
      if (fields.isNotEmpty) return fields;
    }
    final message = body['message'] ?? body['detail'];
    if (message is String && message.isNotEmpty) return message;
    return 'erreur SasPay ($code).';
  }
}
