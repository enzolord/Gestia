import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/customers/domain/customer.dart';
import 'package:gestia/features/customers/presentation/customer_providers.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/staff_session.dart';
import '../helpers/test_database.dart';

void main() {
  // Le test d'interface isole l'UI de la base : les données sont fournies
  // par override (base en mémoire pour la caisse) ; la couche données a ses
  // propres tests.
  late AppDatabase db;
  late StaffMemberRow owner;

  setUp(() async {
    db = createTestDatabase();
    owner = await createTestOwner(db);
  });
  // Fermée hors de la zone de test : la fermeture drift attend de vrais
  // événements asynchrones.
  tearDown(() => db.close());

  Widget app({
    List<Customer> customers = const [],
    GestiaEdition edition = GestiaEdition.restaurant,
    bool signedIn = true,
  }) {
    return ProviderScope(
      overrides: [
        if (signedIn) signedInAs(owner),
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

  testWidgets('verrouillé au démarrage : connexion par code PIN', (
    tester,
  ) async {
    await tester.pumpWidget(app(signedIn: false));
    await tester.pumpAndSettle();
    expect(find.text('Qui êtes-vous ?'), findsOneWidget);

    await tester.tap(find.byKey(Key('signin-${owner.id}')));
    await tester.pumpAndSettle();
    await enterPin(tester, '9999');
    expect(find.textContaining('Code PIN erroné. 4 essais'), findsOneWidget);

    await enterPin(tester, testOwnerPin);
    expect(find.text('Qui êtes-vous ?'), findsNothing);
    expect(find.byIcon(Icons.point_of_sale), findsWidgets);

    // Changer d'utilisateur reverrouille le poste.
    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-lock')));
    await tester.pumpAndSettle();
    expect(find.text('Qui êtes-vous ?'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('premier lancement : création du propriétaire et de son PIN', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await db.delete(db.staffMembers).go();
    });
    await tester.pumpWidget(app(signedIn: false));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('owner-setup-submit')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('owner-setup-name')), 'Awa');
    await tester.enterText(find.byKey(const Key('owner-setup-pin')), '1234');
    await tester.enterText(
      find.byKey(const Key('owner-setup-confirm')),
      '1234',
    );
    await tester.tap(find.byKey(const Key('owner-setup-submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('évitez les suites'), findsWidgets);

    await tester.enterText(find.byKey(const Key('owner-setup-pin')), '7391');
    await tester.enterText(
      find.byKey(const Key('owner-setup-confirm')),
      '7391',
    );
    await tester.tap(find.byKey(const Key('owner-setup-submit')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('owner-setup-submit')), findsNothing);
    expect(find.byIcon(Icons.point_of_sale), findsWidgets);

    await unmount(tester);
  });

  testWidgets('un cuisinier ne voit que ses modules', (tester) async {
    final cook = await tester.runAsync(
      () => testStaffDirectory(
        db,
      ).createMember('Bruno', StaffRole.cook, pin: '4826', actorId: owner.id),
    );
    await tester.pumpWidget(app(signedIn: false));
    await tester.pumpAndSettle();
    await signInWithPin(tester, cook!, pin: '4826');

    expect(find.text('Cuisine'), findsWidgets);
    expect(find.text('Stocks'), findsWidgets);
    expect(find.text('Caisse'), findsNothing);
    expect(find.text('Rapports'), findsNothing);

    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu-staff')), findsNothing);

    await unmount(tester);
  });

  testWidgets('le propriétaire ajoute un membre depuis Personnel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-staff')));
    await tester.pumpAndSettle();
    expect(find.text('Mme Ngo (vous)'), findsOneWidget);
    expect(find.text('Rôles et droits'), findsOneWidget);

    await tester.tap(find.byKey(const Key('staff-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('staff-name')), 'Awa');
    await tester.enterText(find.byKey(const Key('staff-pin-field')), '4826');
    await tester.enterText(find.byKey(const Key('staff-pin-confirm')), '4826');
    await tester.tap(find.byKey(const Key('staff-save')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Awa'), findsOneWidget);
    expect(find.text('Caissier · PIN défini'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('Paramètres : le préfixe des tickets se règle', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('account-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu-settings')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('settings-prefix')), 'bar');
    await tester.tap(find.byKey(const Key('settings-prefix-save')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Préfixe des tickets : BAR.'), findsOneWidget);

    await unmount(tester);
  });
}
