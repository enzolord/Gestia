import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';

void main() {
  // Le test d'interface isole l'UI de la base : les données sont fournies
  // par override (base en mémoire pour la caisse) ; la couche données a ses
  // propres tests.
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  // Fermée hors de la zone de test : la fermeture drift attend de vrais
  // événements asynchrones.
  tearDown(() => db.close());

  Widget app({
    List<Customer> customers = const [],
    GestiaEdition edition = GestiaEdition.restaurant,
  }) {
    return ProviderScope(
      overrides: [
        editionProvider.overrideWithValue(edition),
        databaseProvider.overrideWithValue(db),
        customerSearchProvider.overrideWith(
          (ref, query) => Stream.value(customers),
        ),
      ],
      child: const GestiaApp(),
    );
  }

  /// Démonte l'application pour fermer les flux drift avant la fin du test.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('démarre sur la caisse', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Caisse'), findsWidgets);
    expect(find.byIcon(Icons.point_of_sale), findsWidgets);

    await unmount(tester);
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

    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();

    expect(find.text('Awa Ngono'), findsOneWidget);
    expect(find.textContaining('+237 6 90 00 00 00'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('affiche un état vide sans client', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.people_outline));
    await tester.pumpAndSettle();

    expect(find.text('Aucun client pour le moment.'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('le restaurant ne contient aucun module hôtel', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Hôtel'), findsNothing);
    expect(find.text('Planning'), findsNothing);
    expect(find.text('Réservations'), findsNothing);

    await unmount(tester);
  });

  testWidgets('Gestia Hôtel est une application à part', (tester) async {
    await tester.pumpWidget(app(edition: GestiaEdition.hotel));
    await tester.pumpAndSettle();

    expect(find.text('Planning'), findsWidgets);
    expect(find.text('Ménage'), findsOneWidget);
    expect(find.text('Caisse'), findsNothing);
    expect(find.text('Cuisine'), findsNothing);

    await unmount(tester);
  });
}
