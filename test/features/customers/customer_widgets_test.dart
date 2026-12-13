import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/customers/domain/loyalty.dart';
import 'package:gestia/features/customers/presentation/widgets/customer_form_dialog.dart';
import 'package:gestia/features/customers/presentation/widgets/loyalty_redeem_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> open(WidgetTester tester, Widget dialog) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
  }

  testWidgets('le formulaire refuse un numéro invalide', (tester) async {
    await open(tester, const CustomerFormDialog());
    await tester.enterText(find.byKey(const Key('customer-name')), 'Awa');
    await tester.enterText(find.byKey(const Key('customer-phone')), '12345');
    await tester.tap(find.text('Enregistrer'));
    await tester.pump();
    expect(
      find.text('Numéro camerounais invalide (9 chiffres).'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('customer-consent')), findsOneWidget);
  });

  testWidgets('propose le maximum de points utilisables', (tester) async {
    int? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await showDialog<int>(
              context: context,
              builder: (_) => const LoyaltyRedeemDialog(
                program: LoyaltyProgram(),
                balance: 300,
                totalXaf: 400,
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Utiliser 200 pts'), findsOneWidget);
    await tester.tap(find.byKey(const Key('loyalty-redeem')));
    await tester.pumpAndSettle();
    expect(chosen, 200);
  });
}
