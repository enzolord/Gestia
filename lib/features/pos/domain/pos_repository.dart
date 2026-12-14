import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:gestia/features/pos/domain/pos_order.dart';
import 'package:meta/meta.dart';

/// Règle métier de la caisse non respectée. Le message s'affiche tel quel.
@immutable
class PosException implements Exception {
  const PosException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Résultat d'un encaissement.
@immutable
class CashReceipt {
  const CashReceipt({
    required this.ticketNumber,
    required this.totalXaf,
    required this.receivedXaf,
    this.discountXaf = 0,
    this.pointsRedeemed = 0,
    this.pointsEarned = 0,
  });

  final String ticketNumber;
  final int totalXaf;
  final int receivedXaf;

  /// Réduction réglée en points de fidélité.
  final int discountXaf;
  final int pointsRedeemed;
  final int pointsEarned;

  /// Reste à payer en espèces après la réduction fidélité.
  int get dueXaf => totalXaf - discountXaf;

  int get changeXaf => receivedXaf - dueXaf;
}

/// Table de la salle proposée à l'ouverture d'un ticket.
@immutable
class PosTable {
  const PosTable({required this.id, required this.label});

  final String id;
  final String label;
}

/// Prise de commande et encaissement, indépendants du stockage.
///
/// Toutes les opérations fonctionnent hors ligne : elles écrivent dans la
/// base locale et dans le journal de synchronisation, dans une même
/// transaction.
abstract interface class PosRepository {
  Stream<PosMenu> watchMenu();
  Future<List<PosTable>> tables();

  Future<String> openOrder({required OrderType type, String? tableId});
  Stream<PosOrder?> watchOrder(String orderId);
  Stream<List<PosOrder>> watchActiveOrders();

  /// Ajoute un article. Un article à variantes ou à options exige sa
  /// [selection] ; le libellé et le prix de la ligne en tiennent compte.
  Future<void> addItem(
    String orderId,
    String menuItemId, {
    MenuSelection selection = const MenuSelection(),
  });

  /// Ajoute (delta > 0) ou retire (delta < 0) des unités d'une ligne non
  /// envoyée. Une ligne à zéro est supprimée.
  Future<void> changeQuantity(String lineId, int delta);

  /// Envoie en cuisine les lignes non encore envoyées.
  Future<void> sendToKitchen(String orderId);

  /// Associe un client au ticket (ou le retire avec `null`).
  Future<void> attachCustomer(String orderId, String? customerId);

  /// Encaisse le ticket en espèces. Les lignes non envoyées le sont au
  /// passage. [redeemPoints] points de fidélité du client du ticket
  /// réduisent le montant dû.
  Future<CashReceipt> payCash(
    String orderId, {
    required int receivedXaf,
    int redeemPoints = 0,
  });

  /// Annule un ticket dont rien n'est encore parti en cuisine. L'annulation
  /// est inscrite au journal d'audit avec son [reason] éventuel.
  Future<void> cancel(String orderId, {String? reason});
}
