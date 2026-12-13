import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_page.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftPosRepository pos;

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 13, 12));
    const ids = UuidV7Generator();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    ).seedIfEmpty();
    pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    );
  });

  tearDown(() => db.close());

  Future<void> sendOrder(List<String> items) async {
    final menu = await pos.watchMenu().first;
    final id = await pos.openOrder(type: OrderType.takeaway);
    for (final name in items) {
      await pos.addItem(id, menu.items.firstWhere((i) => i.name == name).id);
    }
    await pos.sendToKitchen(id);
  }

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(clock),
        ],
        child: const MaterialApp(home: Scaffold(body: KitchenPage())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('affiche un écran vide sans commande', (tester) async {
    await pumpPage(tester);
    expect(find.text('Aucun bon en attente.'), findsOneWidget);
    expect(find.text('Tous (0)'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('reçoit un bon en direct et le fait avancer jusqu’au service', (
    tester,
  ) async {
    await pumpPage(tester);

    await tester.runAsync(() => sendOrder(['Eru', 'Poulet DG']));
    await tester.pumpAndSettle();

    expect(find.text('À emporter'), findsOneWidget);
    expect(find.text('n° C1-0001'), findsOneWidget);
    expect(find.text('1 × Eru'), findsOneWidget);
    expect(find.text('À préparer · 0 min'), findsOneWidget);
    expect(find.text('À préparer (1)'), findsOneWidget);

    // Un plat touché passe « En cours ».
    await tester.tap(find.text('1 × Eru'));
    await tester.pumpAndSettle();
    expect(find.text('En cours'), findsOneWidget);

    await tester.tap(find.text('Commencer'));
    await tester.pumpAndSettle();
    expect(find.text('En cours (1)'), findsOneWidget);

    await tester.tap(find.text('Marquer prêt'));
    await tester.pumpAndSettle();
    expect(find.text('Prêt à servir (1)'), findsOneWidget);

    await tester.tap(find.text('Servi'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun bon en attente.'), findsOneWidget);

    await unmount(tester);
  });

  testWidgets('filtre les bons par étape', (tester) async {
    await tester.runAsync(() => sendOrder(['Eru']));
    await pumpPage(tester);

    await tester.tap(find.text('Prêt à servir (0)'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun bon à cette étape.'), findsOneWidget);

    await tester.tap(find.text('Tous (1)'));
    await tester.pumpAndSettle();
    expect(find.text('1 × Eru'), findsOneWidget);

    await unmount(tester);
  });
}
