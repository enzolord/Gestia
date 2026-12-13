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
}

/// Libellés des rôles.
extension StaffRoleLabel on StaffRole {
  String get label => switch (this) {
    StaffRole.owner => 'Propriétaire',
    StaffRole.manager => 'Gérant',
    StaffRole.cashier => 'Caissier',
    StaffRole.waiter => 'Serveur',
    StaffRole.cook => 'Cuisinier',
  };
}
