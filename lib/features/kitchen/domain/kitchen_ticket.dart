import 'package:gestia/features/kitchen/domain/kitchen_status.dart';
import 'package:gestia/features/pos/domain/order_enums.dart';
import 'package:meta/meta.dart';

/// Plat à préparer : une ligne de commande partie en cuisine.
@immutable
class KitchenLine {
  const KitchenLine({
    required this.id,
    required this.name,
    required this.quantity,
    required this.status,
    required this.sentAt,
    this.note,
  });

  final String id;
  final String name;
  final int quantity;
  final String? note;
  final KitchenStatus status;
  final DateTime sentAt;
}

/// Niveau d'attente d'un bon, pour attirer l'œil de la cuisine.
enum KitchenUrgency { normal, late, critical }

/// Bon de cuisine : les plats d'un ticket encore à préparer ou à servir.
@immutable
class KitchenTicket {
  const KitchenTicket({
    required this.orderId,
    required this.ticketNumber,
    required this.type,
    required this.lines,
    this.tableLabel,
  }) : assert(lines.length > 0, 'Un bon contient au moins un plat.');

  /// Attente à partir de laquelle un bon est signalé en retard.
  static const lateAfter = Duration(minutes: 15);

  /// Attente à partir de laquelle un bon est signalé critique.
  static const criticalAfter = Duration(minutes: 25);

  final String orderId;
  final String ticketNumber;
  final OrderType type;
  final String? tableLabel;

  /// Plats non servis, dans l'ordre d'envoi.
  final List<KitchenLine> lines;

  /// Premier envoi en cuisine encore affiché : sert au tri et au chrono.
  DateTime get sentAt =>
      lines.map((l) => l.sentAt).reduce((a, b) => a.isBefore(b) ? a : b);

  /// Étape la moins avancée : c'est elle qui fait avancer le bon.
  KitchenStatus get status =>
      lines.map((l) => l.status).reduce((a, b) => a.index <= b.index ? a : b);

  /// Tous les plats sont prêts : le bon attend d'être servi.
  bool get isReady => status == KitchenStatus.ready;

  /// Lignes envoyées après le premier envoi (ajouts en cours de repas).
  bool isAddition(KitchenLine line) => line.sentAt.isAfter(sentAt);

  Duration waitingAt(DateTime now) {
    final wait = now.difference(sentAt);
    return wait.isNegative ? Duration.zero : wait;
  }

  /// Un bon prêt n'est plus en retard côté cuisine : il attend la salle.
  KitchenUrgency urgencyAt(DateTime now) {
    if (isReady) return KitchenUrgency.normal;
    final wait = waitingAt(now);
    if (wait >= criticalAfter) return KitchenUrgency.critical;
    if (wait >= lateAfter) return KitchenUrgency.late;
    return KitchenUrgency.normal;
  }
}
