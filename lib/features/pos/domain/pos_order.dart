import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/order_totals.dart';
import 'package:meta/meta.dart';

/// Article vendable, tel que la caisse l'affiche.
@immutable
class MenuEntry {
  const MenuEntry({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.priceXaf,
    this.sendToKitchen = true,
    this.description,
    this.variants = const [],
    this.optionGroups = const [],
  });

  final String id;
  final String categoryId;
  final String name;
  final int priceXaf;

  /// `false` pour ce qui ne passe pas par la cuisine (boissons servies au
  /// bar, par exemple).
  final bool sendToKitchen;
  final String? description;

  /// Variantes disponibles : l'une d'elles doit être choisie.
  final List<MenuVariant> variants;

  /// Groupes d'options proposés, avec leurs choix disponibles.
  final List<MenuOptionGroup> optionGroups;

  /// Un appui ouvre le choix de la variante ou des options.
  bool get needsChoice => variants.isNotEmpty || optionGroups.isNotEmpty;

  /// Prix affiché : celui de la variante la moins chère, le cas échéant.
  int get fromPriceXaf => variants.isEmpty
      ? priceXaf
      : variants.map((v) => v.priceXaf).reduce((a, b) => a < b ? a : b);
}

@immutable
class MenuSection {
  const MenuSection({required this.id, required this.name});

  final String id;
  final String name;
}

/// Carte affichée par la caisse : catégories triées et articles disponibles.
@immutable
class PosMenu {
  const PosMenu({required this.sections, required this.items});

  static const empty = PosMenu(sections: [], items: []);

  final List<MenuSection> sections;
  final List<MenuEntry> items;

  bool get isEmpty => items.isEmpty;

  List<MenuEntry> itemsOf(String? sectionId) => sectionId == null
      ? items
      : items.where((i) => i.categoryId == sectionId).toList();
}

@immutable
class PosOrderLine {
  const PosOrderLine({
    required this.id,
    required this.menuItemId,
    required this.name,
    required this.unitPriceXaf,
    required this.quantity,
    required this.kitchenStatus,
    this.note,
    this.sentToKitchenAt,
  });

  final String id;
  final String menuItemId;
  final String name;
  final int unitPriceXaf;
  final int quantity;
  final String? note;
  final KitchenStatus kitchenStatus;
  final DateTime? sentToKitchenAt;

  /// Une ligne envoyée en cuisine est figée.
  bool get isSent => sentToKitchenAt != null;

  int get subtotalXaf => unitPriceXaf * quantity;

  PricedLine get priced =>
      PricedLine(unitPriceXaf: unitPriceXaf, quantity: quantity);
}

/// Client associé à un ticket, avec son solde de points.
@immutable
class PosCustomer {
  const PosCustomer({
    required this.id,
    required this.name,
    required this.loyaltyPoints,
    this.phone,
  });

  final String id;
  final String name;
  final String? phone;
  final int loyaltyPoints;
}

/// Ticket de caisse en cours ou clos.
@immutable
class PosOrder {
  const PosOrder({
    required this.id,
    required this.ticketNumber,
    required this.status,
    required this.type,
    required this.lines,
    this.tableLabel,
    this.paidXaf = 0,
    this.customer,
  });

  final String id;
  final String ticketNumber;
  final OrderStatus status;
  final OrderType type;
  final String? tableLabel;
  final List<PosOrderLine> lines;
  final int paidXaf;
  final PosCustomer? customer;

  int get totalXaf => OrderTotals.totalXaf(lines.map((l) => l.priced));

  int get itemCount => lines.fold(0, (n, l) => n + l.quantity);

  bool get isEmpty => lines.isEmpty;

  /// Encore modifiable : ni payé, ni annulé.
  bool get isActive =>
      status == OrderStatus.open || status == OrderStatus.sentToKitchen;

  bool get hasUnsentLines => lines.any((l) => !l.isSent);

  bool get hasSentLines => lines.any((l) => l.isSent);
}
