// Les contraintes CHECK de drift référencent la colonne elle-même.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:gestia/core/database/tables/sync_columns.dart';
import 'package:gestia/features/customers/data/customer_tables.dart';
import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/menu/data/menu_tables.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/staff/data/staff_tables.dart';

@DataClassName('OrderRow')
class Orders extends Table with SyncColumns {
  /// Numéro de ticket lisible, préfixé par l'appareil pour rester unique
  /// hors ligne (ex. `C1-0042`).
  TextColumn get ticketNumber => text()();
  TextColumn get status => textEnum<OrderStatus>()();
  TextColumn get type => textEnum<OrderType>()();
  TextColumn get tableId => text().nullable().references(DiningTables, #id)();
  TextColumn get customerId => text().nullable().references(Customers, #id)();
  TextColumn get staffId => text().references(StaffMembers, #id)();
  IntColumn get totalXaf => integer().withDefault(const Constant(0))();
  DateTimeColumn get closedAt => dateTime().nullable()();
}

/// Ligne de commande. Nom et prix sont copiés au moment de la vente pour
/// que l'historique reste juste si la carte change.
@DataClassName('OrderLineRow')
class OrderLines extends Table with SyncColumns {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get menuItemId => text().references(MenuItems, #id)();
  TextColumn get nameSnapshot => text()();
  IntColumn get unitPriceXaf => integer()();
  IntColumn get quantity => integer().check(quantity.isBiggerThanValue(0))();
  TextColumn get note => text().nullable()();
  TextColumn get kitchenStatus => textEnum<KitchenStatus>().withDefault(
    Constant(KitchenStatus.pending.name),
  )();

  /// Moment de l'envoi en cuisine ; `null` tant que la ligne est un
  /// brouillon modifiable. Une ligne envoyée ne peut plus être réduite ni
  /// supprimée depuis la caisse (traçabilité, lutte contre la fraude).
  DateTimeColumn get sentToKitchenAt => dateTime().nullable()();
}

@DataClassName('PaymentRow')
class Payments extends Table with SyncColumns {
  TextColumn get orderId => text().references(Orders, #id)();
  TextColumn get method => textEnum<PaymentMethod>()();
  IntColumn get amountXaf => integer().check(amountXaf.isBiggerThanValue(0))();

  /// Référence de transaction Mobile Money, le cas échéant.
  TextColumn get reference => text().nullable()();
}
