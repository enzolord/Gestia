import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/menu/data/drift_menu_repository.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/presentation/menu_page.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/presentation/pos_providers.dart';
import 'package:gestia/features/pos/presentation/widgets/menu_panel.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/staff_session.dart';
import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FixedClock clock;
  late DriftMenuRepository menu;
  late String owner;
  late String category;
  const ids = UuidV7Generator();

  late StaffMemberRow ownerRow;

  setUp(() async {
    db = createTestDatabase();
    clock = FixedClock(DateTime.utc(2026, 12, 14, 9));
    menu = DriftMenuRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    );
    ownerRow = await StaffDirectory(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    ).createOwner('Awa');
    owner = ownerRow.id;
    category = await menu.createCategory('Plats', staffId: owner);
  });

  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(clock),
          signedInAs(ownerRow),
        ],
        child: MaterialApp(home: Scaffold(body: page)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('carte vide : propose d’ajouter, d’importer ou d’essayer', (
    tester,
  ) async {
    await pump(tester, const MenuPage());
    expect(find.text('La carte est vide.'), findsOneWidget);
    expect(find.text('Importer ma carte'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('ajoute un article depuis la fiche, puis le met en rupture', (
    tester,
  ) async {
    await pump(tester, const MenuPage());
    // Seul responsable : il signe d'office les modifications.
    expect(find.text('Awa (Propriétaire)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('menu-add-item')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('item-name')), 'Ndolé');
    await tester.enterText(find.byKey(const Key('item-price')), '5 000');
    await tester.tap(find.byKey(const Key('item-save')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Ndolé'), findsOneWidget);
    expect(find.text('5 000 FCFA'), findsOneWidget);
    final item = (await tester.runAsync(() => menu.watchCatalog().first))!
        .items
        .single;
    expect(item.priceXaf, 5000);

    await tester.tap(find.byKey(Key('menu-available-${item.id}')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final after = (await tester.runAsync(() => menu.watchCatalog().first))!
        .item(item.id)!;
    expect(after.isAvailable, isFalse);
    expect(find.text('En rupture (1)'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('à la caisse, un article à variantes demande un choix', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final group = await menu.saveOptionGroup(
        const OptionGroupDraft(
          name: 'Accompagnement',
          minSelect: 1,
          options: [
            OptionDraft(name: 'Frites'),
            OptionDraft(name: 'Plantain', priceDeltaXaf: 500),
          ],
        ),
        staffId: owner,
      );
      await menu.saveItem(
        MenuItemDraft(
          categoryId: category,
          name: 'Poulet DG',
          priceXaf: 0,
          variants: const [
            VariantDraft(name: 'Demi', priceXaf: 3500),
            VariantDraft(name: 'Entier', priceXaf: 6500),
          ],
          optionGroupIds: [group],
        ),
        staffId: owner,
      );
    });
    await pump(tester, const MenuPanel());
    expect(find.text('dès 3 500 FCFA'), findsOneWidget);

    await tester.tap(find.text('Poulet DG'));
    await tester.pumpAndSettle();
    expect(
      find.text('Variante  1 choix obligatoire', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Entier'));
    await tester.pump();
    await tester.tap(find.text('Plantain'));
    await tester.pump();
    expect(find.text('Ajouter · 7 000 FCFA'), findsOneWidget);
    await tester.tap(find.byKey(const Key('choice-confirm')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MenuPanel)),
    );
    final orderId = container.read(currentOrderIdProvider);
    expect(orderId, isNotNull);
    final pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    );
    final order = (await tester.runAsync(
      () => pos.watchOrder(orderId!).first,
    ))!;
    expect(order.lines.single.name, 'Poulet DG (Entier) + Plantain');
    expect(order.lines.single.unitPriceXaf, 7000);
    await unmount(tester);
  });
}
