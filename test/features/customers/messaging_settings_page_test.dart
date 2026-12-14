import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/customers/presentation/messaging_settings_page.dart';
import 'package:gestia/features/payments/data/saspay_config_store.dart';
import 'package:gestia/features/payments/presentation/payment_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('enregistre les identifiants Orange dans le coffre', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final secrets = InMemorySecretStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secretStoreProvider.overrideWithValue(secrets),
          pendingMessagesProvider.overrideWith((_) => Stream.value(0)),
          failedMessagesProvider.overrideWith((_) => Stream.value(0)),
        ],
        child: const MaterialApp(home: MessagingSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('messaging-backend-orange')));
    await tester.pumpAndSettle();
    expect(
      find.text('Identifiants manquants : mode démonstration'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('orange-save')));
    await tester.pump();
    expect(secrets.values.containsKey('messaging.orange.client_id'), isFalse);

    await tester.enterText(
      find.byKey(const Key('orange-client-id')),
      'clientid123',
    );
    await tester.enterText(
      find.byKey(const Key('orange-client-secret')),
      'secret12345',
    );
    await tester.tap(find.byKey(const Key('orange-save')));
    await tester.pumpAndSettle();

    expect(secrets.values['messaging.backend'], 'orange');
    expect(secrets.values['messaging.orange.client_secret'], 'secret12345');
    expect(secrets.values['messaging.orange.sender_number'], '2370000');
    expect(
      find.text('Identifiants manquants : mode démonstration'),
      findsNothing,
    );
    expect(find.byKey(const Key('messaging-test-send')), findsOneWidget);
    // Le secret n'est jamais réaffiché en clair.
    expect(find.text('secret12345'), findsNothing);
  });
}
