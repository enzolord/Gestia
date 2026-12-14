import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/staff_authorization.dart';

final staffDirectoryProvider = FutureProvider<StaffDirectory>((ref) async {
  return StaffDirectory(
    db: ref.watch(databaseProvider),
    ids: ref.watch(idGeneratorProvider),
    clock: ref.watch(clockProvider),
    deviceId: await ref.watch(deviceIdProvider.future),
  );
});

/// Responsables autorisés à émettre un avoir.
final creditNoteStaffProvider = StreamProvider<List<StaffMemberRow>>((
  ref,
) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchWithRoles(StaffPermissions.creditNote);
});

/// Tout le personnel (écran Personnel), comptes désactivés compris.
final allStaffProvider = StreamProvider<List<StaffMemberRow>>((ref) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchAll();
});

/// Comptes qui peuvent se connecter sur l'écran de verrouillage.
final signInAccountsProvider = StreamProvider<List<StaffMemberRow>>((
  ref,
) async* {
  final staff = await ref.watch(staffDirectoryProvider.future);
  yield* staff.watchSignInAccounts();
});
