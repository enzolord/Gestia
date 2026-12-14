import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/staff_session.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late StaffMemberRow owner;

  setUp(() async {
    db = createTestDatabase();
    owner = await createTestOwner(db);
  });
  tearDown(() => db.close());

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), signedInAs(owner)],
        child: const GestiaApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Démonte l'application pour fermer les flux drift avant la fin du test.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('prend une commande et l’encaisse en espèces, hors ligne', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('La carte est vide.'), findsOneWidget);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Poulet DG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Poulet DG').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bière 65 cl'));
    await tester.pumpAndSettle();

    expect(find.text('Ticket n° C1-0001'), findsOneWidget);
    expect(find.text('14 000 FCFA'), findsOneWidget);
    expect(find.textContaining('Hors ligne'), findsOneWidget);

    await tester.tap(find.text('Envoyer en cuisine'));
    await tester.pumpAndSettle();
    expect(
      find.text('Envoyé en cuisine. Fonctionne aussi sans Internet.'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.done_all), findsNWidgets(2));

    await tester.tap(find.text('Encaisser'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Espèces'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '15000',
    );
    await tester.pumpAndSettle();
    expect(find.text('Monnaie à rendre : 1 000 FCFA'), findsOneWidget);
    await tester.tap(find.text('Valider le paiement'));
    await tester.pumpAndSettle();

    expect(find.textContaining('C1-0001 encaissé'), findsOneWidget);
    expect(find.text('Aucun ticket ouvert'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('bloque la validation si le montant reçu est insuffisant', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eru'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Encaisser'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Espèces'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      '3000',
    );
    await tester.pumpAndSettle();

    expect(find.text('Il manque 500 FCFA'), findsOneWidget);
    final validate = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Valider le paiement'),
    );
    expect(validate.onPressed, isNull);

    await unmount(tester);
  });

  testWidgets('encaisse par Orange Money avec demande au client', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eru'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Encaisser'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orange Money'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile Money · 3 500 FCFA'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('momo-phone')), '699123456');
    await tester.tap(find.text('Envoyer la demande'));
    // Pas de pumpAndSettle : l'indicateur d'attente tourne sans fin et la
    // caisse consulte l'opérateur toutes les 5 s.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('En attente de validation par le client'), findsOneWidget);

    await tester.tap(find.text('Vérifier le paiement'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('C1-0001 payé par Orange Money'),
      findsOneWidget,
    );
    expect(find.text('Aucun ticket ouvert'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('encaisse MTN MoMo hors ligne avec la référence du SMS', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eru'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Encaisser'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MTN MoMo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pas d’Internet ? Saisir la référence du SMS'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('momo-reference')),
      'mp240101.1234.a1',
    );
    await tester.tap(find.text('Valider avec la référence'));
    await tester.pumpAndSettle();

    expect(find.textContaining('référence à vérifier'), findsOneWidget);
    expect(find.text('1 paiement(s) Mobile Money à vérifier'), findsOneWidget);

    await tester.tap(find.text('Vérifier'));
    await tester.pumpAndSettle();
    expect(find.text('1 paiement(s) Mobile Money à vérifier'), findsNothing);

    await unmount(tester);
  });

  testWidgets('ouvre un ticket sur une table', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Nouveau ticket'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Table 4'));
    await tester.tap(find.text('Ouvrir le ticket'));
    await tester.pumpAndSettle();

    expect(find.text('Sur place · Table 4'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('recherche un plat sans tenir compte des accents', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Charger la carte de démonstration'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'ndole');
    await tester.pumpAndSettle();
    expect(find.text('Ndolé crevettes'), findsOneWidget);
    expect(find.text('Poulet DG'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('Aucun article ne correspond'), findsOneWidget);

    await unmount(tester);
  });
}
