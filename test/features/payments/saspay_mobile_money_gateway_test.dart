import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';
import 'package:gestia/features/payments/data/saspay_mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money.dart';
import 'package:gestia/features/payments/domain/mobile_money_gateway.dart';
import 'package:gestia/features/payments/domain/mobile_money_settings.dart';
import 'package:gestia/features/payments/domain/saspay_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _config = SasPayConfig(
  secretKey: 'sk_test_abcdefgh1234',
  contactEmail: 'caisse@resto.cm',
);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  late List<http.Request> requests;

  SasPayMobileMoneyGateway gateway(
    http.Response Function(http.Request) handler,
  ) {
    requests = [];
    return SasPayMobileMoneyGateway(
      config: _config,
      client: MockClient((request) async {
        requests.add(request);
        return handler(request);
      }),
    );
  }

  group('requestPayment', () {
    test('envoie un softpay idempotent et renvoie l’id SasPay', () async {
      final g = gateway(
        (_) => _json({
          'message': 'Payment pushed successfully',
          'id': 'pay-1',
          'status': 'PENDING',
          'checkout_url': '',
        }, 201),
      );

      final id = await g.requestPayment(
        operator: MobileMoneyOperator.orangeMoney,
        phone: '+237690123456',
        amountXaf: 4500,
        externalId: 'tx-42',
        description: 'Gestia ticket 12',
      );

      expect(id, 'pay-1');
      final r = requests.single;
      expect(r.method, 'POST');
      expect(
        r.url.toString(),
        'https://api.saspay.me/api/v1/payments/softpay/',
      );
      expect(r.headers['Authorization'], 'Bearer sk_test_abcdefgh1234');
      expect(r.headers['Idempotency-Key'], 'tx-42');
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      expect(body['amount'], '4500');
      expect(body['currency'], 'XAF');
      expect(body['country'], 'CM');
      expect(body['network'], 'orange_cm');
      expect(body['fee_charge_mode'], 'DEDUCTED');
      expect(body['customer'], containsPair('phone', '+237690123456'));
      expect(body['customer'], containsPair('email', 'caisse@resto.cm'));
    });

    test('lit la réponse dans l’enveloppe success/data', () async {
      final g = gateway(
        (_) => _json({
          'success': true,
          'data': {'id': 'pay-2', 'status': 'PENDING'},
          'code': 201,
        }, 201),
      );
      expect(
        await g.requestPayment(
          operator: MobileMoneyOperator.mtnMomo,
          phone: '+237670000001',
          amountXaf: 1000,
          externalId: 'tx',
          description: 'd',
        ),
        'pay-2',
      );
      expect(
        jsonDecode(requests.single.body),
        containsPair('network', 'mtn_cm'),
      );
    });

    test('erreur métier : demande refusée avec le message SasPay', () {
      final g = gateway(
        (_) => _json({
          'success': false,
          'error': {'message': 'Numéro invalide', 'code': 'invalid_phone'},
          'code': 422,
        }, 422),
      );
      expect(
        () => g.requestPayment(
          operator: MobileMoneyOperator.mtnMomo,
          phone: '+237670000001',
          amountXaf: 1000,
          externalId: 'tx',
          description: 'd',
        ),
        throwsA(
          isA<MobileMoneyRequestRefused>().having(
            (e) => e.message,
            'message',
            'Numéro invalide',
          ),
        ),
      );
    });

    test('panne, limite de débit ou coupure : opérateur injoignable', () async {
      for (final status in [500, 503, 429]) {
        final g = gateway((_) => _json({}, status));
        await expectLater(
          g.requestPayment(
            operator: MobileMoneyOperator.mtnMomo,
            phone: '+237670000001',
            amountXaf: 1000,
            externalId: 'tx',
            description: 'd',
          ),
          throwsA(isA<MobileMoneyUnavailable>()),
        );
      }
      final offline = SasPayMobileMoneyGateway(
        config: _config,
        client: MockClient((_) => throw http.ClientException('no route')),
      );
      await expectLater(
        offline.status(
          operator: MobileMoneyOperator.mtnMomo,
          providerReference: 'p',
        ),
        throwsA(isA<MobileMoneyUnavailable>()),
      );
    });

    test('clé refusée (401)', () {
      final g = gateway((_) => _json({'detail': 'bad key'}, 401));
      expect(
        () => g.requestPayment(
          operator: MobileMoneyOperator.mtnMomo,
          phone: '+237670000001',
          amountXaf: 1000,
          externalId: 'tx',
          description: 'd',
        ),
        throwsA(isA<MobileMoneyRequestRefused>()),
      );
    });
  });

  group('status', () {
    Future<GatewayStatus> statusFor(Map<String, dynamic> body) =>
        gateway((_) => _json(body)).status(
          operator: MobileMoneyOperator.orangeMoney,
          providerReference: 'p-1',
        );

    test('traduit les statuts SasPay', () async {
      expect(
        (await statusFor({'status': 'PENDING'})).outcome,
        GatewayOutcome.pending,
      );
      expect(
        (await statusFor({'status': 'SUCCESS'})).outcome,
        GatewayOutcome.successful,
      );
      expect(
        (await statusFor({'status': 'FAILED'})).outcome,
        GatewayOutcome.failed,
      );
      expect(
        (await statusFor({'status': 'CANCELLED'})).outcome,
        GatewayOutcome.failed,
      );
      expect(requests.single.url.path, '/api/v1/payments/p-1/verify/');
    });

    test('paiement inconnu (404) : échec', () async {
      final s =
          await gateway(
            (_) => _json({'message': 'Not found', 'code': 'not_found'}, 404),
          ).status(
            operator: MobileMoneyOperator.orangeMoney,
            providerReference: 'x',
          );
      expect(s.outcome, GatewayOutcome.failed);
    });
  });

  group('verifyReference', () {
    Map<String, dynamic> page(List<Map<String, dynamic>> results) => {
      'success': true,
      'data': {'next': null, 'previous': null, 'results': results},
      'code': 200,
    };

    Future<GatewayStatus> verify(
      List<Map<String, dynamic>> results, {
      int amount = 3000,
    }) => gateway((_) => _json(page(results))).verifyReference(
      operator: MobileMoneyOperator.mtnMomo,
      reference: 'MP240101.1234.A5',
      amountXaf: amount,
    );

    test('cherche la référence dans les transactions', () async {
      await verify([]);
      expect(requests.single.url.path, '/api/v1/transactions/');
      expect(requests.single.url.queryParameters['search'], 'MP240101.1234.A5');
    });

    test('paiement réussi du bon montant : confirmé', () async {
      final s = await verify([
        {
          'reference': 'MP240101.1234.A5',
          'status': 'SUCCESS',
          'currency': 'XAF',
          'amounts': {'requested': '3000.00', 'charged': '3075.00'},
        },
      ]);
      expect(s.outcome, GatewayOutcome.successful);
    });

    test('montant différent : rejeté', () async {
      final s = await verify([
        {
          'external_reference': 'mp240101.1234.a5',
          'status': 'SUCCESS',
          'amounts': {'requested': '2500.00'},
        },
      ]);
      expect(s.outcome, GatewayOutcome.failed);
      expect(s.reason, contains('2500'));
    });

    test('paiement échoué chez SasPay : rejeté', () async {
      final s = await verify([
        {'reference': 'MP240101.1234.A5', 'status': 'FAILED'},
      ]);
      expect(s.outcome, GatewayOutcome.failed);
    });

    test('introuvable ou payout homonyme : reste à vérifier', () async {
      expect((await verify([])).outcome, GatewayOutcome.pending);
      expect(
        (await verify([
          {
            'reference': 'MP240101.1234.A5',
            'status': 'SUCCESS',
            'flow_direction': 'OUT',
          },
          {'reference': 'AUTRE', 'status': 'SUCCESS'},
        ])).outcome,
        GatewayOutcome.pending,
      );
    });
  });

  group('SasPayConfigStore', () {
    test('enregistre, relit et efface les réglages', () async {
      final secrets = InMemorySecretStore();
      final store = SasPayConfigStore(secrets);
      expect(await store.load(), isNull);

      await store.save(
        const SasPayConfig(
          secretKey: ' sk_live_abcdefgh9876 ',
          contactEmail: 'a@b.cm',
          feeMode: SasPayFeeMode.addOn,
        ),
      );
      final loaded = (await store.load())!;
      expect(loaded.secretKey, 'sk_live_abcdefgh9876');
      expect(loaded.isLive, isTrue);
      expect(loaded.feeMode, SasPayFeeMode.addOn);
      expect(loaded.maskedKey, 'sk_live_••••9876');

      await store.clear();
      expect(await store.load(), isNull);
      expect(secrets.values, isEmpty);
    });

    test('valide le format de la clé et de l’e-mail', () {
      expect(SasPayConfig.validateKey('sk_test_12345678'), isNull);
      expect(SasPayConfig.validateKey('pk_live_12345678'), isNotNull);
      expect(SasPayConfig.validateKey('sk_live_'), isNotNull);
      expect(SasPayConfig.validateEmail('caisse@resto.cm'), isNull);
      expect(SasPayConfig.validateEmail('caisse'), isNotNull);
    });
  });

  group('mode d’encaissement', () {
    test('démonstration sans réglage, SasPay si une clé existe', () async {
      final store = SasPayConfigStore(InMemorySecretStore());
      expect(await store.loadChannel(), MobileMoneyChannel.demo);
      await store.save(_config);
      expect(await store.loadChannel(), MobileMoneyChannel.sasPay);
      await store.saveChannel(MobileMoneyChannel.manual);
      expect(await store.loadChannel(), MobileMoneyChannel.manual);
    });
  });
}
