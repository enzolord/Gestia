import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Le test d'interface isole l'UI de la base : les données sont fournies
  // par override ; la couche données a ses propres tests.
  Widget app({List<Customer> customers = const []}) => ProviderScope(
    overrides: [
      customersProvider.overrideWith((ref) => Stream.value(customers)),
    ],
    child: const GestiaApp(),
  );

  testWidgets('démarre sur la caisse', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Caisse'), findsWidgets);
    expect(find.byIcon(Icons.point_of_sale), findsWidgets);
  });

  testWidgets('navigue vers les clients et affiche la liste', (tester) async {
    await tester.pumpWidget(
      app(
        customers: const [
          Customer(id: '1', fullName: 'Awa Ngono', phone: '+237690000000'),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.people));
    await tester.pumpAndSettle();

    expect(find.text('Awa Ngono'), findsOneWidget);
    expect(find.text('+237690000000'), findsOneWidget);
  });

  testWidgets('affiche un état vide sans client', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.people));
    await tester.pumpAndSettle();

    expect(find.text('Aucun client pour le moment.'), findsOneWidget);
  });
}
