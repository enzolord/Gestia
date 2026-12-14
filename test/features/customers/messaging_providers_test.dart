import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/customers/data/messaging_config_store.dart';
import 'package:gestia/features/customers/data/orange_sms_provider.dart';
import 'package:gestia/features/customers/data/twilio_messaging_provider.dart';
import 'package:gestia/features/customers/domain/messaging.dart';
import 'package:gestia/features/customers/domain/messaging_settings.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const _orange = OrangeSmsConfig(
  clientId: 'clientid123',
  clientSecret: 'secret12345',
  senderName: 'MONRESTO',
);

// Faux identifiants construits à l'exécution (pas de secret dans le dépôt).
final String _sid = 'AC${'0' * 32}';
final String _token = 'f' * 32;

final TwilioConfig _twilio = TwilioConfig(
  accountSid: _sid,
  authToken: _token,
  smsFrom: 'MONRESTO',
  whatsappFrom: '+14155238886',
);

void main() {
  late List<http.Request> requests;

  MockClient client(http.Response Function(http.Request) handler) {
    requests = [];
    return MockClient((request) async {
      requests.add(request);
      return handler(request);
    });
  }

  http.Response orangeOk(http.Request r) => r.url.path == '/oauth/v3/token'
      ? _json({'access_token': 'tok-1', 'expires_in': '3600'})
      : _json({
          'outboundSMSMessageRequest': {
            'resourceURL':
                'https://api.orange.com/smsmessaging/v1/outbound/'
                'tel%3A%2B2370000/requests/abc-123',
          },
        }, 201);

  group('OrangeSmsProvider', () {
    test('obtient un jeton puis envoie le SMS', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client(orangeOk),
      );
      final result = await provider.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'Merci !',
      );
      expect(result.isSent, isTrue);
      expect(result.providerMessageId, 'orange:abc-123');

      final token = requests.first;
      expect(token.url.path, '/oauth/v3/token');
      expect(
        token.headers['Authorization'],
        'Basic ${base64Encode(utf8.encode('clientid123:secret12345'))}',
      );
      expect(token.body, 'grant_type=client_credentials');

      final send = requests.last;
      expect(
        send.url.toString(),
        'https://api.orange.com/smsmessaging/v1/outbound/'
        'tel%3A%2B2370000/requests',
      );
      expect(send.headers['Authorization'], 'Bearer tok-1');
      final body = jsonDecode(send.body) as Map<String, dynamic>;
      expect(body['outboundSMSMessageRequest'], {
        'address': 'tel:+237699000001',
        'senderAddress': 'tel:+2370000',
        'senderName': 'MONRESTO',
        'outboundSMSTextMessage': {'message': 'Merci !'},
      });
    });

    test('réutilise le jeton tant qu’il est valable', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client(orangeOk),
        clock: FixedClock(DateTime.utc(2026, 12, 14)),
      );
      for (var i = 0; i < 3; i++) {
        await provider.send(
          channel: MessageChannel.sms,
          to: '+237699000001',
          body: 'x',
        );
      }
      expect(requests.where((r) => r.url.path == '/oauth/v3/token').length, 1);
    });

    test('renouvelle le jeton une fois sur 401', () async {
      var sends = 0;
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client((r) {
          if (r.url.path == '/oauth/v3/token') return orangeOk(r);
          sends++;
          return sends == 1
              ? _json({'code': 42, 'message': 'Expired credentials'}, 401)
              : orangeOk(r);
        }),
      );
      final result = await provider.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'x',
      );
      expect(result.isSent, isTrue);
      expect(requests.where((r) => r.url.path == '/oauth/v3/token').length, 2);
    });

    test('identifiants refusés : échec définitif', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client((_) => _json({'error': 'invalid_client'}, 401)),
      );
      final result = await provider.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'x',
      );
      expect(result.isSent, isFalse);
      expect(result.retryable, isFalse);
    });

    test('refus métier : échec définitif avec le motif Orange', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client(
          (r) => r.url.path == '/oauth/v3/token'
              ? orangeOk(r)
              : _json({
                  'requestError': {
                    'policyException': {
                      'messageId': 'POL0001',
                      'text': 'Not enough units',
                    },
                  },
                }, 403),
        ),
      );
      final result = await provider.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'x',
      );
      expect(result.retryable, isFalse);
      expect(result.error, contains('Not enough units'));
    });

    test('panne serveur ou réseau : reste en file', () async {
      final server = OrangeSmsProvider(
        config: _orange,
        client: client(
          (r) => r.url.path == '/oauth/v3/token'
              ? orangeOk(r)
              : http.Response('oups', 503),
        ),
      );
      final r1 = await server.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'x',
      );
      expect(r1.isSent, isFalse);
      expect(r1.retryable, isTrue);

      final offline = OrangeSmsProvider(
        config: _orange,
        client: MockClient((_) => throw http.ClientException('hors ligne')),
      );
      final r2 = await offline.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'x',
      );
      expect(r2.retryable, isTrue);
    });

    test('WhatsApp refusé sans appel réseau', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client(orangeOk),
      );
      final result = await provider.send(
        channel: MessageChannel.whatsapp,
        to: '+237699000001',
        body: 'x',
      );
      expect(result.retryable, isFalse);
      expect(requests, isEmpty);
    });

    test('crédit restant', () async {
      final provider = OrangeSmsProvider(
        config: _orange,
        client: client(
          (r) => r.url.path == '/oauth/v3/token'
              ? orangeOk(r)
              : _json([
                  {'availableUnits': 120, 'status': 'ACTIVE'},
                  {'availableUnits': '30', 'status': 'ACTIVE'},
                ]),
        ),
      );
      expect(await provider.remainingUnits(), 150);
    });
  });

  group('TwilioMessagingProvider', () {
    test('envoie un SMS', () async {
      final provider = TwilioMessagingProvider(
        config: _twilio,
        client: client((_) => _json({'sid': 'SM123'}, 201)),
      );
      final result = await provider.send(
        channel: MessageChannel.sms,
        to: '+237699000001',
        body: 'Merci !',
      );
      expect(result.providerMessageId, 'twilio:SM123');
      final r = requests.single;
      expect(
        r.url.path,
        '/2010-04-01/Accounts/${_twilio.accountSid}/Messages.json',
      );
      expect(r.bodyFields, {
        'To': '+237699000001',
        'From': 'MONRESTO',
        'Body': 'Merci !',
      });
      expect(
        r.headers['Authorization'],
        'Basic ${base64Encode(utf8.encode('${_twilio.accountSid}:'
        '${_twilio.authToken}'))}',
      );
    });

    test('envoie un WhatsApp', () async {
      final provider = TwilioMessagingProvider(
        config: _twilio,
        client: client((_) => _json({'sid': 'SM9'}, 201)),
      );
      await provider.send(
        channel: MessageChannel.whatsapp,
        to: '+237699000001',
        body: 'x',
      );
      expect(requests.single.bodyFields['To'], 'whatsapp:+237699000001');
      expect(requests.single.bodyFields['From'], 'whatsapp:+14155238886');
    });

    test('sans numéro WhatsApp : échec définitif', () async {
      final provider = TwilioMessagingProvider(
        config: TwilioConfig(accountSid: _sid, authToken: _token),
        client: client((_) => _json({}, 201)),
      );
      final result = await provider.send(
        channel: MessageChannel.whatsapp,
        to: '+237699000001',
        body: 'x',
      );
      expect(result.retryable, isFalse);
      expect(requests, isEmpty);
    });

    test('classe les erreurs', () async {
      Future<ProviderResult> withStatus(int status) => TwilioMessagingProvider(
        config: _twilio,
        client: client(
          (_) => _json({'code': 21211, 'message': 'Invalid To'}, status),
        ),
      ).send(channel: MessageChannel.sms, to: '+237699000001', body: 'x');

      final invalid = await withStatus(400);
      expect(invalid.retryable, isFalse);
      expect(invalid.error, contains('21211'));
      expect((await withStatus(401)).retryable, isFalse);
      expect((await withStatus(429)).retryable, isTrue);
      expect((await withStatus(500)).retryable, isTrue);
    });
  });

  group('MessagingConfigStore', () {
    test('démonstration par défaut, puis enregistre et efface', () async {
      final secrets = InMemorySecretStore();
      final store = MessagingConfigStore(secrets);
      expect(await store.loadBackend(), MessagingBackend.demo);
      expect(await store.loadOrange(), isNull);

      await store.saveBackend(MessagingBackend.orange);
      await store.saveOrange(_orange);
      await store.saveTwilio(_twilio);
      expect(await store.loadBackend(), MessagingBackend.orange);
      final orange = (await store.loadOrange())!;
      expect(orange.clientSecret, 'secret12345');
      expect(orange.senderNumber, '2370000');
      expect(orange.senderName, 'MONRESTO');
      expect((await store.loadTwilio())!.whatsappFrom, '+14155238886');

      await store.clearOrange();
      await store.clearTwilio();
      expect(await store.loadOrange(), isNull);
      expect(await store.loadTwilio(), isNull);
      expect(secrets.values.keys, ['messaging.backend']);
    });
  });

  group('validation', () {
    test('formats acceptés et refusés', () {
      expect(OrangeSmsConfig.validateSenderName('MON RESTO'), isNull);
      expect(
        OrangeSmsConfig.validateSenderName('NOM BEAUCOUP TROP'),
        isNotNull,
      );
      expect(OrangeSmsConfig.validateSenderNumber('2370000'), isNull);
      expect(OrangeSmsConfig.validateSenderNumber('+2370000'), isNotNull);
      expect(TwilioConfig.validateSid(_twilio.accountSid), isNull);
      expect(TwilioConfig.validateSid('AC123'), isNotNull);
      expect(TwilioConfig.validateToken(_twilio.authToken), isNull);
      expect(TwilioConfig.validateWhatsappFrom('14155238886'), isNotNull);
      expect(_orange.maskedSecret, '••••2345');
    });
  });
}
