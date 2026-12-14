import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/features/staff/domain/staff_role.dart';

/// Membre du personnel connecté sur cet appareil (`null` : poste
/// verrouillé). La session vit en mémoire : un redémarrage verrouille.
final currentStaffProvider = NotifierProvider<CurrentStaff, StaffMemberRow?>(
  CurrentStaff.new,
);

class CurrentStaff extends Notifier<StaffMemberRow?> {
  @override
  StaffMemberRow? build() => null;

  // ignore: use_setters_to_change_properties, action explicite de session.
  void signIn(StaffMemberRow staff) => state = staff;

  /// Met à jour le compte connecté (renommage, changement de rôle).
  void refresh(StaffMemberRow staff) {
    if (state?.id == staff.id) state = staff;
  }

  void signOut() => state = null;
}

/// Vrai si le membre connecté a l'un des `roles`.
extension CurrentStaffCan on StaffMemberRow? {
  bool can(Set<StaffRole> roles) => this != null && roles.contains(this!.role);
}
