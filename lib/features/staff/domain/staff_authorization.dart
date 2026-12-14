import 'package:gestia/features/staff/domain/staff_role.dart';
import 'package:meta/meta.dart';

/// Action refusée faute de droits. Le message s'affiche tel quel.
@immutable
class AuthorizationException implements Exception {
  const AuthorizationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Rôles autorisés pour les actions sensibles.
abstract final class StaffPermissions {
  /// Avoirs et remboursements : responsables uniquement.
  static const Set<StaffRole> creditNote = {StaffRole.owner, StaffRole.manager};

  /// Clôture Z : responsables et caissiers.
  static const Set<StaffRole> zReport = {
    StaffRole.owner,
    StaffRole.manager,
    StaffRole.cashier,
  };

  /// Mise hors service d'une chambre et remise en service : responsables.
  static const Set<StaffRole> roomOutOfService = {
    StaffRole.owner,
    StaffRole.manager,
  };

  /// Gestion de la carte (articles, prix, options) : responsables.
  static const Set<StaffRole> menu = {StaffRole.owner, StaffRole.manager};

  /// Mise en rupture et remise en vente d'un article de la carte : aussi
  /// la caisse et la cuisine, qui constatent le manque en service.
  static const Set<StaffRole> menuAvailability = {
    StaffRole.owner,
    StaffRole.manager,
    StaffRole.cashier,
    StaffRole.cook,
  };

  /// Personnel à qui confier une tâche de ménage.
  static const Set<StaffRole> housekeeping = {
    StaffRole.housekeeper,
    StaffRole.manager,
  };

  /// Gestion du personnel (comptes, rôles, codes PIN) : responsables.
  static const Set<StaffRole> manageStaff = {
    StaffRole.owner,
    StaffRole.manager,
  };

  /// Réglages de l'appareil (préfixe des tickets, verrouillage) :
  /// responsables.
  static const Set<StaffRole> settings = {StaffRole.owner, StaffRole.manager};

  /// Rôles qu'un membre de rôle [actor] peut créer ou modifier. Le
  /// propriétaire gère tout le monde ; le gérant gère les équipes, mais ni
  /// les gérants ni le propriétaire.
  static Set<StaffRole> manageableBy(StaffRole actor) => switch (actor) {
    StaffRole.owner => StaffRole.values.toSet(),
    StaffRole.manager => {
      StaffRole.cashier,
      StaffRole.waiter,
      StaffRole.cook,
      StaffRole.housekeeper,
    },
    _ => const {},
  };

  /// Récapitulatif des droits affiché dans l'écran Personnel.
  static const List<(String, Set<StaffRole>)> overview = [
    ('Gérer le personnel et les codes PIN', manageStaff),
    ("Réglages de l'appareil", settings),
    ('Avoirs et remboursements', creditNote),
    ('Clôture Z', zReport),
    ('Chambre hors service', roomOutOfService),
  ];
}

/// Libellés des rôles.
extension StaffRoleLabel on StaffRole {
  String get label => switch (this) {
    StaffRole.owner => 'Propriétaire',
    StaffRole.manager => 'Gérant',
    StaffRole.cashier => 'Caissier',
    StaffRole.waiter => 'Serveur',
    StaffRole.cook => 'Cuisinier',
    StaffRole.housekeeper => 'Ménage',
  };

  /// Ce que fait le rôle, en une phrase.
  String get description => switch (this) {
    StaffRole.owner => 'Tous les droits, y compris sur les gérants.',
    StaffRole.manager =>
      'Supervise : personnel, avoirs, clôtures, stocks et réglages.',
    StaffRole.cashier => 'Encaisse, clôture la caisse et suit les clients.',
    StaffRole.waiter => 'Prend les commandes et suit la cuisine.',
    StaffRole.cook => 'Écran cuisine et stocks.',
    StaffRole.housekeeper => 'Tâches de ménage des chambres.',
  };
}
