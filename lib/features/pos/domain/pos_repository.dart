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
  });

  final String ticketNumber;
  final int totalXaf;
  final int receivedXaf;

  int get changeXaf => receivedXaf - totalXaf;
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

  Future<void> addItem(String orderId, String menuItemId);

  /// Ajoute (delta > 0) ou retire (delta < 0) des unités d'une ligne non
  /// envoyée. Une ligne à zéro est supprimée.
  Future<void> changeQuantity(String lineId, int delta);

  /// Envoie en cuisine les lignes non encore envoyées.
  Future<void> sendToKitchen(String orderId);

  /// Encaisse le ticket en espèces. Les lignes non envoyées le sont au
  /// passage.
  Future<CashReceipt> payCash(String orderId, {required int receivedXaf});

  /// Annule un ticket dont rien n'est encore parti en cuisine.
  Future<void> cancel(String orderId);
}
