import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/app/app.dart';
import 'package:gestia/app/shell.dart';
import 'package:gestia/app/theme.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/edition.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/kitchen/presentation/kitchen_actions.dart';
import 'package:gestia/features/menu/data/demo_menu_seeder.dart';
import 'package:gestia/features/pos/data/drift_pos_repository.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/staff_session.dart';
import '../helpers/test_database.dart';

/// Audit d'affichage : chaque écran de chaque produit, en thème clair et
/// sombre, sur téléphone, tablette et PC de caisse. Vérifie qu'aucun texte
/// n'est illisible sur son fond (contraste WCAG AA) et que rien ne déborde.
void main() {
  group('palette', () {
    for (final (name, p) in [
      ('claire', GestiaPalette.light),
      ('sombre', GestiaPalette.dark),
    ]) {
      test('couples texte / fond lisibles en version $name', () {
        final pairs = {
          'ink/surface': (p.ink, p.surface),
          'ink/canvas': (p.ink, p.canvas),
          'muted/surface': (p.muted, p.surface),
          'muted/canvas': (p.muted, p.canvas),
          'success': (p.successFg, p.successBg),
          'warning': (p.warningFg, p.warningBg),
          'danger': (p.dangerFg, p.dangerBg),
          'puce sélectionnée': (p.canvas, p.ink),
        };
        final scheme =
            (name == 'claire' ? GestiaTheme.light() : GestiaTheme.dark())
                .colorScheme;
        pairs['pastille'] = (scheme.onError, scheme.error);
        for (final status in KitchenStatus.values) {
          final c = kitchenStatusColors(status, p);
          pairs['cuisine ${status.name} en-tête'] = (c.onHeader, c.header);
          pairs['cuisine ${status.name} bouton'] = (c.onButton, c.button);
          pairs['cuisine ${status.name} pastille'] = (c.onChip, c.chip);
        }
        pairs.forEach((label, pair) {
          expect(
            contrastRatio(pair.$1, pair.$2),
            greaterThanOrEqualTo(4.5),
            reason: label,
          );
        });
      });
    }
  });

  late AppDatabase db;
  late StaffMemberRow owner;

  // Vraie police de l'application : les largeurs de texte (et donc les
  // débordements) sont celles des appareils.
  setUpAll(() async {
    final loader = FontLoader(GestiaTheme.fontFamily);
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/inter/Inter-$weight.ttf'));
    }
    await loader.load();
  });
  setUp(() async {
    db = createTestDatabase();
    owner = await createTestOwner(db);
  });
  tearDown(() => db.close());

  /// Données de démonstration : carte, et trois bons en cuisine à des
  /// étapes différentes (comme sur la capture du restaurateur).
  Future<void> seed() async {
    const clock = SystemClock();
    const ids = UuidV7Generator();
    await DemoMenuSeeder(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    ).seedIfEmpty();
    final pos = DriftPosRepository(
      db: db,
      ids: ids,
      clock: clock,
      deviceId: 'caisse',
    );
    final menu = await pos.watchMenu().first;
    for (final items in [
      ['Eru'],
      ['Beignets haricots', 'Poulet DG'],
      ['Bâton de manioc'],
    ]) {
      final id = await pos.openOrder(type: OrderType.dineIn);
      for (final name in items) {
        final item = menu.items.where((i) => i.name == name).firstOrNull;
        if (item != null) await pos.addItem(id, item.id);
      }
      await pos.sendToKitchen(id);
    }
  }

  const sizes = {
    'téléphone': Size(390, 844),
    'tablette': Size(800, 1280),
    'PC': Size(1920, 1080),
  };

  for (final edition in GestiaEdition.values) {
    for (final brightness in Brightness.values) {
      for (final MapEntry(key: device, value: size) in sizes.entries) {
        testWidgets(
          '${edition.displayName}, thème ${brightness.name}, $device',
          (tester) async {
            await tester.runAsync(seed);
            tester.platformDispatcher.platformBrightnessTestValue = brightness;
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.platformDispatcher.clearAllTestValues);
            addTearDown(tester.view.reset);
            // Démonte l'application même en cas d'échec, pour fermer les
            // flux drift avant la base.
            addTearDown(() async {
              await tester.pumpWidget(const SizedBox());
              await tester.pumpAndSettle();
            });

            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  editionProvider.overrideWithValue(edition),
                  databaseProvider.overrideWithValue(db),
                  signedInAs(owner),
                ],
                child: const GestiaApp(),
              ),
            );
            await tester.pumpAndSettle();

            for (final destination in AppDestination.of(edition)) {
              final tab = find.text(destination.label).hitTestable();
              await tester.tap(tab.last);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '${destination.label} : débordement ou erreur',
              );
              final problems = unreadableTexts(tester);
              expect(
                problems,
                isEmpty,
                reason: '${destination.label} : texte peu lisible',
              );
            }
          },
        );
      }
    }
  }
}

/// Textes visibles dont le contraste avec le fond est sous le seuil WCAG AA
/// (4,5:1, ou 3:1 pour les grands textes).
List<String> unreadableTexts(WidgetTester tester) {
  final problems = <String>[];
  // Puces et pastilles peignent leur fond elles-mêmes, hors de l'arbre de
  // rendu : leurs couleurs sont vérifiées par le test de palette.
  final selfPainted = {
    for (final type in [RawChip, Badge])
      ...tester.renderObjectList(
        find.descendant(of: find.byType(type), matching: find.byType(RichText)),
      ),
  };
  final paragraphs = tester
      .renderObjectList<RenderParagraph>(find.byType(RichText))
      .where((n) => n.hasSize && n.size.height > 0 && !selfPainted.contains(n));
  for (final node in paragraphs) {
    final style = node.text.style;
    final color = style?.color;
    final background = _backgroundOf(node);
    if (color == null || background == null || color.a <= 0.5) continue;
    final size = style?.fontSize ?? 14;
    final bold = (style?.fontWeight ?? FontWeight.w400).value >= 700;
    final large = size >= 24 || (bold && size >= 18.66);
    final ratio = contrastRatio(
      Color.alphaBlend(color, background),
      background,
    );
    if (ratio < (large ? 3 : 4.5)) {
      problems.add(
        '« ${node.text.toPlainText()} » : ${ratio.toStringAsFixed(2)}:1',
      );
    }
  }
  return problems;
}

/// Premier fond opaque sous un texte (boîte décorée, Material, ColoredBox).
Color? _backgroundOf(RenderObject node) {
  final layers = <Color>[];
  for (var n = node.parent; n != null; n = n.parent) {
    final c = switch (n) {
      RenderDecoratedBox(:final BoxDecoration decoration) => decoration.color,
      RenderPhysicalShape(:final color) => color,
      RenderPhysicalModel(:final color) => color,
      _ => _coloredBoxColor(n),
    };
    if (c == null || c.a == 0) continue;
    layers.add(c);
    if (c.a == 1) break;
  }
  if (layers.isEmpty || layers.last.a < 1) return null;
  return layers.reversed.reduce(
    (below, above) => Color.alphaBlend(above, below),
  );
}

/// La boîte d'un `ColoredBox` est privée : on lit sa couleur
/// dynamiquement.
Color? _coloredBoxColor(RenderObject node) {
  if (node.runtimeType.toString() != '_RenderColoredBox') return null;
  return (node as dynamic).color as Color;
}

/// Rapport de contraste WCAG 2.x entre deux couleurs opaques.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final (hi, lo) = la > lb ? (la, lb) : (lb, la);
  return (hi + 0.05) / (lo + 0.05);
}
