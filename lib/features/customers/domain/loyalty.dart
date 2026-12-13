import 'package:meta/meta.dart';

/// Nature d'une écriture de points. Stockée par nom : n'en renommer
/// aucune, seulement en ajouter.
enum LoyaltyKind {
  /// Points gagnés à l'encaissement d'un ticket.
  earn,

  /// Points utilisés en réduction d'un ticket.
  redeem,

  /// Correction manuelle ou reprise d'un solde existant.
  adjustment,

  /// Points gagnés repris après un remboursement (avoir).
  reversal,
}

/// Règles du programme de fidélité.
///
/// Par défaut : 1 point par tranche de 100 FCFA payés, 1 point vaut
/// 2 FCFA de réduction, utilisable à partir de 50 points.
@immutable
class LoyaltyProgram {
  const LoyaltyProgram({
    this.xafPerPoint = 100,
    this.pointValueXaf = 2,
    this.minRedeemPoints = 50,
  }) : assert(xafPerPoint > 0, 'xafPerPoint > 0'),
       assert(pointValueXaf > 0, 'pointValueXaf > 0');

  /// Montant payé (FCFA) qui rapporte un point.
  final int xafPerPoint;

  /// Valeur d'un point utilisé, en FCFA.
  final int pointValueXaf;

  /// Seuil en dessous duquel les points ne sont pas utilisables.
  final int minRedeemPoints;

  /// Points gagnés pour [paidXaf] FCFA payés (hors réduction fidélité).
  int pointsEarned(int paidXaf) => paidXaf <= 0 ? 0 : paidXaf ~/ xafPerPoint;

  /// Réduction accordée pour [points] points.
  int discountXaf(int points) => points * pointValueXaf;

  /// Points utilisables sur un ticket de [totalXaf] avec un solde de
  /// [balance] : jamais plus que le solde ni que le ticket.
  int maxRedeemable({required int balance, required int totalXaf}) {
    if (balance < minRedeemPoints || totalXaf <= 0) return 0;
    final byTotal = totalXaf ~/ pointValueXaf;
    return balance < byTotal ? balance : byTotal;
  }
}

/// Écriture du journal de points, telle que la fiche client l'affiche.
@immutable
class LoyaltyEntry {
  const LoyaltyEntry({
    required this.id,
    required this.kind,
    required this.points,
    required this.createdAt,
    this.ticketNumber,
    this.note,
  });

  final String id;
  final LoyaltyKind kind;
  final int points;
  final DateTime createdAt;
  final String? ticketNumber;
  final String? note;
}
