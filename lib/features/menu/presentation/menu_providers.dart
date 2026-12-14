import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/menu/data/drift_menu_repository.dart';
import 'package:gestia/features/menu/domain/menu.dart';
import 'package:gestia/features/menu/domain/menu_repository.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';
import 'package:gestia/features/staff/presentation/staff_providers.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';

final menuRepositoryProvider = FutureProvider<MenuRepository>((ref) async {
  return DriftMenuRepository(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

final menuCatalogProvider = StreamProvider<MenuCatalog>((ref) async* {
  final repository = await ref.watch(menuRepositoryProvider.future);
  yield* repository.watchCatalog();
});

/// Personnel pouvant intervenir sur la carte (contenu ou ruptures).
final menuStaffProvider = StreamProvider<List<StaffMemberRow>>((ref) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchWithRoles(StaffPermissions.menuAvailability);
});

/// Membre du personnel qui signe les modifications de la carte sur cet
/// écran : le membre connecté, ou un responsable validé par code PIN.
/// Remis à zéro à chaque changement d'utilisateur.
final menuEditorIdProvider = NotifierProvider<MenuEditorId, String?>(
  MenuEditorId.new,
);

class MenuEditorId extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(currentStaffProvider);
    return null;
  }

  String? get current => state;

  set current(String? value) => state = value;
}
