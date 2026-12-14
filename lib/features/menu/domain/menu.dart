import 'package:meta/meta.dart';

/// Règle de la carte non respectée. Le message s'affiche tel quel.
@immutable
class MenuException implements Exception {
  const MenuException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Bornes de saisie de la carte.
abstract final class MenuLimits {
  /// Prix maximal d'un article ou d'un supplément : au-delà, c'est presque
  /// toujours une faute de frappe (un zéro de trop).
  static const maxPriceXaf = 10000000;

  static const categoryNameLength = 80;
  static const itemNameLength = 120;
  static const variantNameLength = 60;
  static const optionNameLength = 60;
  static const groupNameLength = 80;
  static const descriptionLength = 300;

  /// Nombre maximal de choix d'un groupe d'options.
  static const maxSelect = 20;
}

@immutable
class MenuCategory {
  const MenuCategory({
    required this.id,
    required this.name,
    required this.sortOrder,
    this.itemCount = 0,
  });

  final String id;
  final String name;
  final int sortOrder;

  /// Articles actifs de la catégorie.
  final int itemCount;
}

/// Variante d'un article (taille, format) avec son prix.
@immutable
class MenuVariant {
  const MenuVariant({
    required this.id,
    required this.name,
    required this.priceXaf,
    this.isAvailable = true,
  });

  final String id;
  final String name;
  final int priceXaf;
  final bool isAvailable;
}

/// Choix d'un groupe d'options et son supplément.
@immutable
class MenuOption {
  const MenuOption({
    required this.id,
    required this.name,
    this.priceDeltaXaf = 0,
    this.isAvailable = true,
  });

  final String id;
  final String name;
  final int priceDeltaXaf;
  final bool isAvailable;
}

/// Groupe d'options partagé entre articles (accompagnements, suppléments,
/// cuisson...).
@immutable
class MenuOptionGroup {
  const MenuOptionGroup({
    required this.id,
    required this.name,
    required this.options,
    this.minSelect = 0,
    this.maxSelect = 1,
    this.usedBy = 0,
  });

  final String id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<MenuOption> options;

  /// Articles actifs qui proposent ce groupe.
  final int usedBy;

  bool get isRequired => minSelect > 0;

  /// Règle de choix, en clair.
  String get ruleLabel {
    if (minSelect == 0) {
      return maxSelect == 1
          ? 'Facultatif, 1 choix'
          : 'Facultatif, $maxSelect choix au plus';
    }
    if (minSelect == maxSelect) {
      return minSelect == 1
          ? '1 choix obligatoire'
          : '$minSelect choix obligatoires';
    }
    return 'De $minSelect à $maxSelect choix';
  }

  List<MenuOption> get availableOptions =>
      options.where((o) => o.isAvailable).toList();
}

/// Article de la carte et tout ce qui s'y rattache, pour l'écran de gestion.
@immutable
class MenuItemDetails {
  const MenuItemDetails({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.priceXaf,
    this.description,
    this.isAvailable = true,
    this.sendToKitchen = true,
    this.sortOrder = 0,
    this.variants = const [],
    this.optionGroupIds = const [],
    this.recipeCostXaf,
    this.missingIngredients = const [],
  });

  final String id;
  final String categoryId;
  final String name;

  /// Prix de vente ; pour un article à variantes, le plus bas d'entre eux.
  final int priceXaf;
  final String? description;

  /// `false` : en rupture, masqué de la caisse.
  final bool isAvailable;
  final bool sendToKitchen;
  final int sortOrder;
  final List<MenuVariant> variants;
  final List<String> optionGroupIds;

  /// Coût matière de la fiche technique ; `null` sans fiche technique.
  final int? recipeCostXaf;

  /// Ingrédients de la fiche technique en rupture de stock.
  final List<String> missingIngredients;

  bool get hasVariants => variants.isNotEmpty;

  /// Prix affiché « dès » : la variante disponible la moins chère.
  int get fromPriceXaf {
    final prices = [
      for (final v in variants)
        if (v.isAvailable) v.priceXaf,
    ];
    if (prices.isEmpty) return priceXaf;
    return prices.reduce((a, b) => a < b ? a : b);
  }

  /// Part du coût matière dans le prix de vente (0.3 = 30 %).
  double? get foodCostRatio {
    final cost = recipeCostXaf;
    if (cost == null || priceXaf <= 0) return null;
    return cost / priceXaf;
  }

  /// Marge brute par vente (prix - coût matière).
  int? get grossMarginXaf {
    final cost = recipeCostXaf;
    return cost == null ? null : priceXaf - cost;
  }
}

/// La carte complète, telle que l'écran de gestion l'affiche.
@immutable
class MenuCatalog {
  const MenuCatalog({
    required this.categories,
    required this.items,
    required this.optionGroups,
  });

  static const empty = MenuCatalog(categories: [], items: [], optionGroups: []);

  final List<MenuCategory> categories;
  final List<MenuItemDetails> items;
  final List<MenuOptionGroup> optionGroups;

  bool get isEmpty => items.isEmpty;

  List<MenuItemDetails> itemsOf(String categoryId) =>
      items.where((i) => i.categoryId == categoryId).toList();

  MenuItemDetails? item(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  MenuOptionGroup? group(String id) {
    for (final g in optionGroups) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// Articles en rupture (masqués de la caisse).
  int get unavailableCount => items.where((i) => !i.isAvailable).length;
}

/// Variante saisie dans le formulaire d'un article ([id] nul : nouvelle).
@immutable
class VariantDraft {
  const VariantDraft({
    required this.name,
    required this.priceXaf,
    this.id,
    this.isAvailable = true,
  });

  final String? id;
  final String name;
  final int priceXaf;
  final bool isAvailable;
}

/// Option saisie dans le formulaire d'un groupe ([id] nul : nouvelle).
@immutable
class OptionDraft {
  const OptionDraft({
    required this.name,
    this.priceDeltaXaf = 0,
    this.id,
    this.isAvailable = true,
  });

  final String? id;
  final String name;
  final int priceDeltaXaf;
  final bool isAvailable;
}

/// Article saisi dans le formulaire ([id] nul : nouvel article).
@immutable
class MenuItemDraft {
  const MenuItemDraft({
    required this.categoryId,
    required this.name,
    required this.priceXaf,
    this.id,
    this.description,
    this.sendToKitchen = true,
    this.isAvailable = true,
    this.variants = const [],
    this.optionGroupIds = const [],
  });

  final String? id;
  final String categoryId;
  final String name;
  final int priceXaf;
  final String? description;
  final bool sendToKitchen;
  final bool isAvailable;
  final List<VariantDraft> variants;
  final List<String> optionGroupIds;

  /// Vérifie et nettoie la saisie (espaces, doublons), sinon
  /// [MenuException].
  MenuItemDraft validated() {
    final name = MenuRules.cleanName(
      this.name,
      MenuLimits.itemNameLength,
      what: 'le nom de l’article',
    );
    final description = this.description?.trim();
    if (description != null &&
        description.length > MenuLimits.descriptionLength) {
      throw const MenuException(
        'La description dépasse ${MenuLimits.descriptionLength} caractères.',
      );
    }
    final variants = <VariantDraft>[];
    final seen = <String>{};
    for (final v in this.variants) {
      final vName = MenuRules.cleanName(
        v.name,
        MenuLimits.variantNameLength,
        what: 'le nom de chaque variante',
      );
      if (!seen.add(MenuRules.fold(vName))) {
        throw MenuException('La variante « $vName » est en double.');
      }
      variants.add(
        VariantDraft(
          id: v.id,
          name: vName,
          priceXaf: MenuRules.checkPrice(v.priceXaf),
          isAvailable: v.isAvailable,
        ),
      );
    }
    final price = variants.isEmpty
        ? MenuRules.checkPrice(priceXaf)
        : variants.map((v) => v.priceXaf).reduce((a, b) => a < b ? a : b);
    return MenuItemDraft(
      id: id,
      categoryId: categoryId,
      name: name,
      priceXaf: price,
      description: (description == null || description.isEmpty)
          ? null
          : description,
      sendToKitchen: sendToKitchen,
      isAvailable: isAvailable,
      variants: variants,
      optionGroupIds: optionGroupIds.toSet().toList(),
    );
  }
}

/// Groupe d'options saisi dans le formulaire ([id] nul : nouveau).
@immutable
class OptionGroupDraft {
  const OptionGroupDraft({
    required this.name,
    required this.options,
    this.id,
    this.minSelect = 0,
    this.maxSelect = 1,
  });

  final String? id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<OptionDraft> options;

  OptionGroupDraft validated() {
    final name = MenuRules.cleanName(
      this.name,
      MenuLimits.groupNameLength,
      what: 'le nom du groupe',
    );
    if (options.isEmpty) {
      throw const MenuException('Ajoutez au moins un choix au groupe.');
    }
    final cleaned = <OptionDraft>[];
    final seen = <String>{};
    for (final o in options) {
      final oName = MenuRules.cleanName(
        o.name,
        MenuLimits.optionNameLength,
        what: 'le nom de chaque choix',
      );
      if (!seen.add(MenuRules.fold(oName))) {
        throw MenuException('Le choix « $oName » est en double.');
      }
      cleaned.add(
        OptionDraft(
          id: o.id,
          name: oName,
          priceDeltaXaf: MenuRules.checkPrice(o.priceDeltaXaf),
          isAvailable: o.isAvailable,
        ),
      );
    }
    if (minSelect < 0 || maxSelect < 1 || maxSelect > MenuLimits.maxSelect) {
      throw const MenuException(
        'Le nombre de choix doit aller de 1 à ${MenuLimits.maxSelect}.',
      );
    }
    if (minSelect > maxSelect) {
      throw const MenuException(
        'Le minimum de choix ne peut pas dépasser le maximum.',
      );
    }
    if (minSelect > cleaned.length) {
      throw const MenuException(
        'Le groupe exige plus de choix qu’il n’en propose.',
      );
    }
    return OptionGroupDraft(
      id: id,
      name: name,
      minSelect: minSelect,
      maxSelect: maxSelect,
      options: cleaned,
    );
  }
}

/// Règles communes de saisie.
abstract final class MenuRules {
  static String cleanName(String value, int maxLength, {required String what}) {
    final name = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) throw MenuException('Indiquez $what.');
    if (name.length > maxLength) {
      throw MenuException(
        'Raccourcissez $what ($maxLength caractères au plus).',
      );
    }
    return name;
  }

  static int checkPrice(int priceXaf) {
    if (priceXaf < 0) {
      throw const MenuException('Un prix ne peut pas être négatif.');
    }
    if (priceXaf > MenuLimits.maxPriceXaf) {
      throw const MenuException(
        'Prix trop élevé : vérifiez le nombre de zéros.',
      );
    }
    return priceXaf;
  }

  /// Comparaison sans accents ni casse : « ndole » = « Ndolé ».
  static String fold(String s) {
    const from = 'àâäáãéèêëíìîïóòôöõúùûüçñœ';
    const to = 'aaaaaeeeeiiiiooooouuuucno';
    final buffer = StringBuffer();
    for (final ch in s.trim().toLowerCase().split('')) {
      final i = from.indexOf(ch);
      buffer.write(i < 0 ? ch : to[i]);
    }
    return buffer.toString();
  }
}

/// Choix fait à la caisse pour un article : variante et options.
@immutable
class MenuSelection {
  const MenuSelection({this.variantId, this.optionIds = const []});

  final String? variantId;
  final List<String> optionIds;

  bool get isEmpty => variantId == null && optionIds.isEmpty;
}

/// Libellé et prix unitaire d'un article avec ses choix, tels qu'ils sont
/// copiés sur la ligne du ticket.
@immutable
class PricedSelection {
  const PricedSelection({required this.label, required this.unitPriceXaf});

  final String label;
  final int unitPriceXaf;
}

/// Calcule le libellé et le prix d'un article vendu avec ses choix, en
/// vérifiant les règles de chaque groupe d'options.
abstract final class MenuSelectionPricer {
  /// [variants] et [groups] : ceux de l'article, disponibles ou non.
  static PricedSelection price({
    required String name,
    required int basePriceXaf,
    required List<MenuVariant> variants,
    required List<MenuOptionGroup> groups,
    MenuSelection selection = const MenuSelection(),
  }) {
    var price = basePriceXaf;
    var label = name;
    if (variants.isNotEmpty) {
      final id = selection.variantId;
      if (id == null) {
        throw MenuException('Choisissez une variante de « $name ».');
      }
      final variant = variants.where((v) => v.id == id).firstOrNull;
      if (variant == null) {
        throw const MenuException('Variante inconnue pour cet article.');
      }
      if (!variant.isAvailable) {
        throw MenuException('« ${variant.name} » n’est plus disponible.');
      }
      price = variant.priceXaf;
      label = '$name (${variant.name})';
    } else if (selection.variantId != null) {
      throw const MenuException('Cet article n’a pas de variante.');
    }
    final chosen = selection.optionIds.toSet();
    final names = <String>[];
    var matched = 0;
    for (final group in groups) {
      final picked = [
        for (final o in group.options)
          if (chosen.contains(o.id)) o,
      ];
      matched += picked.length;
      if (picked.length < group.minSelect) {
        throw MenuException(
          group.minSelect == 1
              ? '« ${group.name} » : faites un choix.'
              : '« ${group.name} » : choisissez-en au moins ${group.minSelect}.',
        );
      }
      if (picked.length > group.maxSelect) {
        throw MenuException(
          '« ${group.name} » : ${group.maxSelect} choix au plus.',
        );
      }
      for (final o in picked) {
        if (!o.isAvailable) {
          throw MenuException('« ${o.name} » n’est plus disponible.');
        }
        price += o.priceDeltaXaf;
        names.add(o.name);
      }
    }
    if (matched != chosen.length) {
      throw const MenuException('Option inconnue pour cet article.');
    }
    if (names.isNotEmpty) label = '$label + ${names.join(', ')}';
    return PricedSelection(label: label, unitPriceXaf: price);
  }
}

/// Ligne d'import de carte, déjà vérifiée.
@immutable
class MenuImportRow {
  const MenuImportRow({
    required this.line,
    required this.category,
    required this.name,
    required this.priceXaf,
    this.sendToKitchen,
    this.description,
  });

  /// Numéro de ligne dans le texte collé (à partir de 1).
  final int line;
  final String category;
  final String name;
  final int priceXaf;

  /// `null` : non précisé (nouvel article : envoyé en cuisine).
  final bool? sendToKitchen;
  final String? description;
}

/// Ligne refusée à l'import, avec la raison.
@immutable
class MenuImportError {
  const MenuImportError(this.line, this.message);

  final int line;
  final String message;

  @override
  String toString() => 'Ligne $line : $message';
}

/// Lecture d'une carte collée depuis un tableur ou un fichier texte : une
/// ligne par article, colonnes séparées par `;` ou une tabulation :
///
/// `Catégorie ; Article ; Prix [; Cuisine oui/non] [; Description]`
///
/// Une première ligne d'en-têtes (prix non numérique) est ignorée.
abstract final class MenuImportParser {
  static (List<MenuImportRow>, List<MenuImportError>) parse(String text) {
    final rows = <MenuImportRow>[];
    final errors = <MenuImportError>[];
    final lines = text.split(RegExp(r'\r?\n'));
    for (final (index, raw) in lines.indexed) {
      final number = index + 1;
      if (raw.trim().isEmpty) continue;
      final cells = raw.split(RegExp('[;\t]')).map((c) => c.trim()).toList();
      if (cells.length < 3) {
        errors.add(
          MenuImportError(
            number,
            'il faut au moins catégorie, article et prix.',
          ),
        );
        continue;
      }
      final price = parsePrice(cells[2]);
      if (price == null) {
        if (rows.isEmpty && errors.isEmpty) continue; // en-têtes
        errors.add(MenuImportError(number, 'prix « ${cells[2]} » illisible.'));
        continue;
      }
      bool? kitchen;
      if (cells.length > 3 && cells[3].isNotEmpty) {
        kitchen = _parseBool(cells[3]);
        if (kitchen == null) {
          errors.add(
            MenuImportError(number, 'cuisine « ${cells[3]} » : oui ou non.'),
          );
          continue;
        }
      }
      try {
        final category = MenuRules.cleanName(
          cells[0],
          MenuLimits.categoryNameLength,
          what: 'la catégorie',
        );
        final name = MenuRules.cleanName(
          cells[1],
          MenuLimits.itemNameLength,
          what: 'le nom de l’article',
        );
        MenuRules.checkPrice(price);
        final description = cells.length > 4
            ? cells.sublist(4).join('; ').trim()
            : '';
        if (description.length > MenuLimits.descriptionLength) {
          throw const MenuException('description trop longue.');
        }
        rows.add(
          MenuImportRow(
            line: number,
            category: category,
            name: name,
            priceXaf: price,
            sendToKitchen: kitchen,
            description: description.isEmpty ? null : description,
          ),
        );
      } on MenuException catch (e) {
        errors.add(MenuImportError(number, e.message));
      }
    }
    return (rows, errors);
  }

  /// `6 500`, `6500 FCFA`, `6.500 F` → 6500. Pas de centimes en XAF.
  static int? parsePrice(String raw) {
    final cleaned = raw
        .toUpperCase()
        .replaceAll(RegExp('FCFA|XAF|CFA|F'), '')
        .replaceAll(RegExp(r'[\s  .]'), '');
    if (!RegExp(r'^\d{1,9}$').hasMatch(cleaned)) return null;
    return int.parse(cleaned);
  }

  static bool? _parseBool(String raw) => switch (MenuRules.fold(raw)) {
    'oui' || 'o' || 'yes' || 'y' || '1' || 'x' || 'cuisine' => true,
    'non' || 'n' || 'no' || '0' || 'bar' => false,
    _ => null,
  };
}

/// Bilan d'un import de carte.
@immutable
class MenuImportResult {
  const MenuImportResult({
    this.created = 0,
    this.updated = 0,
    this.unchanged = 0,
    this.categoriesCreated = 0,
    this.errors = const [],
  });

  final int created;
  final int updated;
  final int unchanged;
  final int categoriesCreated;
  final List<MenuImportError> errors;

  String get summary {
    final parts = [
      '$created article${created > 1 ? 's' : ''} ajouté${created > 1 ? 's' : ''}',
      '$updated mis à jour',
      if (unchanged > 0) '$unchanged inchangé${unchanged > 1 ? 's' : ''}',
      if (errors.isNotEmpty)
        '${errors.length} ligne${errors.length > 1 ? 's' : ''} refusée${errors.length > 1 ? 's' : ''}',
    ];
    return parts.join(', ');
  }
}
