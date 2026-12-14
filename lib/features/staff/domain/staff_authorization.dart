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
}
