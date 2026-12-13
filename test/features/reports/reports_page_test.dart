import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/invoicing/data/drift_invoice_repository.dart';
import 'package:gestia/features/invoicing/domain/tax_regime.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  const deviceId = 'device-1';

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  /// Une vente payée et une annulée aujourd'hui, identité fiscale saisie.
  Future<int> seed() async {
    const ids = UuidV7Generator();
    const clock = SystemClock();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: deviceId,
    ).seedIfEmpty();
    final pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: deviceId,
    );
    final menu = await pos.watchMenu().first;
    final paid = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(paid, menu.items.first.id);
    final total = (await pos.watchOrder(paid).first)!.totalXaf;
    await pos.payCash(paid, receivedXaf: total);
    final cancelled = await pos.openOrder(type: OrderType.takeaway);
    await pos.addItem(cancelled, menu.items.first.id);
    await pos.cancel(cancelled, reason: 'Erreur de saisie');
    await DriftInvoiceRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: deviceId,
    ).saveProfile(
      const BusinessProfileInput(
        legalName: 'Chez Mama SARL',
        niu: 'M012345678901A',
        address: 'Rue de la Joie',
        city: 'Douala',
        taxRegime: TaxRegime.simplified,
      ),
    );
    return total;
  }

  Future<void> pumpReports(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          deviceIdProvider.overrideWith((ref) async => deviceId),
        ],
        child: const GestiaApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rapports').first);
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('tableau de bord, publication et vue propriétaire', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await pumpReports(tester);

    expect(find.text('Chiffre d’affaires'), findsOneWidget);
    expect(find.textContaining('Erreur de saisie'), findsWidgets);

    await tester.tap(find.byKey(const Key('remote-publish')));
    await tester.pumpAndSettle();
    expect(find.text('Publié pour le suivi à distance'), findsOneWidget);

    await tester.tap(find.byKey(const Key('remote-open')));
    await tester.pumpAndSettle();
    expect(find.text('Chez Mama SARL'), findsOneWidget);
    expect(find.textContaining('Journal d’audit intact'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    await unmount(tester);
  });

  testWidgets('émet une facture puis l’affiche au format ticket', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await pumpReports(tester);

    await tester.tap(find.text('Factures'));
    await tester.pumpAndSettle();
    expect(find.textContaining('NIU M012345678901A'), findsOneWidget);

    await tester.tap(find.byKey(const Key('invoice-C1-0001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Facture FC1-000001 émise.'), findsOneWidget);
    expect(find.textContaining('DGI : En attente'), findsOneWidget);

    await tester.tap(find.text('FC1-000001'));
    await tester.pumpAndSettle();
    expect(find.textContaining('FACTURE N° FC1-000001'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Journal d’audit'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit-status')), findsOneWidget);
    expect(find.text('Facture émise'), findsOneWidget);
    expect(find.text('Annulation de ticket'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('émet un avoir sur une facture, autorisé par un responsable', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await pumpReports(tester);

    await tester.tap(find.text('Factures'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-C1-0001')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FC1-000001'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('credit-note')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('owner-name')), 'Mme Ngo');
    await tester.tap(find.byKey(const Key('owner-create')));
    await tester.pumpAndSettle();
    expect(find.text('Mme Ngo (Propriétaire)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('credit-add-0')));
    await tester.enterText(
      find.byKey(const Key('credit-reason')),
      'Plat froid',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('credit-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('AC1-000001'), findsOneWidget);

    await tester.tap(find.text('AC1-000001'));
    await tester.pumpAndSettle();
    expect(find.textContaining('AVOIR N° AC1-000001'), findsWidgets);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    await unmount(tester);
  });

  testWidgets('clôture la journée par un rapport Z', (tester) async {
    final total = await tester.runAsync(seed);
    await pumpReports(tester);

    await tester.tap(find.text('Clôture Z'));
    await tester.pumpAndSettle();
    expect(find.text('Période en cours (rapport X)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('z-close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('responsible')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caisse (Caissier)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('z-counted')), '$total');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('z-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Clôture ZC1-000001 enregistrée.'), findsOneWidget);
    expect(find.text('ZC1-000001'), findsOneWidget);

    await tester.tap(find.text('ZC1-000001'));
    await tester.pumpAndSettle();
    expect(find.textContaining('RAPPORT Z N° ZC1-000001'), findsWidgets);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();

    await unmount(tester);
  });
}
