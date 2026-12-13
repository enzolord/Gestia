import 'package:gestia/features/kitchen/domain/kitchen_ticket.dart';
import 'package:meta/meta.dart';

/// Règle de la cuisine non respectée. Le message s'affiche tel quel.
@immutable
class KitchenException implements Exception {
  const KitchenException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Écran cuisine, indépendant du stockage.
///
/// La cuisine ne touche qu'à l'avancement (`kitchenStatus`) des lignes
/// envoyées : quantités, prix et contenu restent figés (anti-fraude). Les
/// changements passent par le journal de synchronisation, dans la même
/// transaction, pour remonter à la caisse et aux tablettes.
abstract interface class KitchenRepository {
  /// Bons à l'écran, du plus ancien au plus récent.
  Stream<List<KitchenTicket>> watchTickets();

  /// Fait passer un plat à l'étape suivante.
  Future<void> advanceLine(String lineId);

  /// Revient d'une étape (erreur de manipulation).
  Future<void> revertLine(String lineId);

  /// Fait avancer d'une étape les plats les moins avancés du bon.
  Future<void> advanceTicket(String orderId);
}
