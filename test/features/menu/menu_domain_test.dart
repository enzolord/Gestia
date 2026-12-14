import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/features/menu/domain/menu.dart';

void main() {
  group('MenuSelectionPricer', () {
    const variants = [
      MenuVariant(id: 'demi', name: 'Demi', priceXaf: 3500),
      MenuVariant(id: 'entier', name: 'Entier', priceXaf: 6500),
      MenuVariant(id: 'xl', name: 'XL', priceXaf: 9000, isAvailable: false),
    ];
    const accompagnement = MenuOptionGroup(
      id: 'acc',
      name: 'Accompagnement',
      minSelect: 1,
      options: [
        MenuOption(id: 'frites', name: 'Frites'),
        MenuOption(id: 'plantain', name: 'Plantain', priceDeltaXaf: 500),
      ],
    );
    const supplements = MenuOptionGroup(
      id: 'sup',
      name: 'Suppléments',
      maxSelect: 2,
      options: [
        MenuOption(id: 'piment', name: 'Piment'),
        MenuOption(id: 'oeuf', name: 'Œuf', priceDeltaXaf: 300),
        MenuOption(id: 'fromage', name: 'Fromage', priceDeltaXaf: 400),
      ],
    );

    PricedSelection price(MenuSelection s) => MenuSelectionPricer.price(
      name: 'Poulet DG',
      basePriceXaf: 3500,
      variants: variants,
      groups: const [accompagnement, supplements],
      selection: s,
    );

    test('compose le libellé et additionne les suppléments', () {
      final p = price(
        const MenuSelection(
          variantId: 'entier',
          optionIds: ['plantain', 'oeuf'],
        ),
      );
      expect(p.label, 'Poulet DG (Entier) + Plantain, Œuf');
      expect(p.unitPriceXaf, 6500 + 500 + 300);
    });

    test('exige une variante disponible', () {
      expect(
        () => price(const MenuSelection(optionIds: ['frites'])),
        throwsA(isA<MenuException>()),
      );
      expect(
        () =>
            price(const MenuSelection(variantId: 'xl', optionIds: ['frites'])),
        throwsA(isA<MenuException>()),
      );
    });

    test('respecte le minimum et le maximum de chaque groupe', () {
      expect(
        () => price(const MenuSelection(variantId: 'demi')),
        throwsA(
          isA<MenuException>().having(
            (e) => e.message,
            'message',
            contains('Accompagnement'),
          ),
        ),
      );
      expect(
        () => price(
          const MenuSelection(
            variantId: 'demi',
            optionIds: ['frites', 'piment', 'oeuf', 'fromage'],
          ),
        ),
        throwsA(isA<MenuException>()),
      );
    });

    test('refuse une option étrangère à l’article', () {
      expect(
        () => price(
          const MenuSelection(variantId: 'demi', optionIds: ['frites', 'x']),
        ),
        throwsA(isA<MenuException>()),
      );
    });

    test('un article simple garde son nom et son prix', () {
      final p = MenuSelectionPricer.price(
        name: 'Eru',
        basePriceXaf: 3500,
        variants: const [],
        groups: const [],
      );
      expect(p.label, 'Eru');
      expect(p.unitPriceXaf, 3500);
    });
  });

  group('MenuImportParser', () {
    test('lit points-virgules, tabulations, prix formatés et en-têtes', () {
      final (rows, errors) = MenuImportParser.parse(
        'Catégorie;Article;Prix\n'
        'Plats;Poulet DG;6 500 FCFA;oui;Poulet; plantain\n'
        'Boissons\tBière 65 cl\t1.000 F\tnon\n'
        '\n'
        'Plats;Eru;abc\n'
        'Plats;Achu\n'
        'Plats;Ndolé;4000;peut-être',
      );
      expect(rows, hasLength(2));
      expect(rows.first.priceXaf, 6500);
      expect(rows.first.sendToKitchen, isTrue);
      expect(rows.first.description, 'Poulet; plantain');
      expect(rows.last.name, 'Bière 65 cl');
      expect(rows.last.priceXaf, 1000);
      expect(rows.last.sendToKitchen, isFalse);
      expect(errors.map((e) => e.line), [5, 6, 7]);
    });

    test('refuse un prix démesuré', () {
      final (rows, errors) = MenuImportParser.parse('Plats;Eru;350000000');
      expect(rows, isEmpty);
      expect(errors.single.message, contains('zéros'));
    });
  });

  group('Brouillons', () {
    test('un article à variantes prend le prix le plus bas', () {
      final d = const MenuItemDraft(
        categoryId: 'c',
        name: '  Poisson   braisé ',
        priceXaf: 0,
        variants: [
          VariantDraft(name: 'Grand', priceXaf: 9000),
          VariantDraft(name: 'Moyen', priceXaf: 7000),
        ],
      ).validated();
      expect(d.name, 'Poisson braisé');
      expect(d.priceXaf, 7000);
    });

    test('refuse les variantes en double et les prix négatifs', () {
      expect(
        () => const MenuItemDraft(
          categoryId: 'c',
          name: 'Bière',
          priceXaf: 0,
          variants: [
            VariantDraft(name: '65 cl', priceXaf: 1000),
            VariantDraft(name: '65 CL', priceXaf: 1200),
          ],
        ).validated(),
        throwsA(isA<MenuException>()),
      );
      expect(
        () => const MenuItemDraft(
          categoryId: 'c',
          name: 'Eru',
          priceXaf: -1,
        ).validated(),
        throwsA(isA<MenuException>()),
      );
    });

    test('vérifie la règle de choix d’un groupe', () {
      expect(
        () => const OptionGroupDraft(
          name: 'Cuisson',
          minSelect: 2,
          options: [OptionDraft(name: 'Saignant')],
        ).validated(),
        throwsA(isA<MenuException>()),
      );
      expect(
        const OptionGroupDraft(
          name: 'Cuisson',
          minSelect: 1,
          options: [
            OptionDraft(name: 'Saignant'),
            OptionDraft(name: 'À point'),
          ],
        ).validated().options,
        hasLength(2),
      );
    });

    test('libellé de la règle de choix', () {
      const g = MenuOptionGroup(id: 'g', name: 'G', options: []);
      expect(g.ruleLabel, 'Facultatif, 1 choix');
      const h = MenuOptionGroup(
        id: 'h',
        name: 'H',
        minSelect: 1,
        maxSelect: 3,
        options: [],
      );
      expect(h.ruleLabel, 'De 1 à 3 choix');
    });
  });
}
