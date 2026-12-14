import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gestia/core/database/app_database.dart';
import 'package:gestia/core/ids/id_generator.dart';
import 'package:gestia/core/time/clock.dart';
import 'package:gestia/features/staff/data/staff_directory.dart';
import 'package:gestia/features/staff/domain/pin_hasher.dart';
import 'package:gestia/features/staff/presentation/staff_session.dart';
import 'package:material_ui/material_ui.dart';

/// PIN du propriétaire créé par [createTestOwner].
const testOwnerPin = '2580';

/// Crée le propriétaire (PIN [testOwnerPin]) dans [db].
Future<StaffMemberRow> createTestOwner(
  AppDatabase db, {
  String deviceId = 'device-test',
}) => testStaffDirectory(
  db,
  deviceId: deviceId,
).setupOwner('Mme Ngo', testOwnerPin);

/// Annuaire rapide pour les tests (peu d'itérations de hachage).
StaffDirectory testStaffDirectory(
  AppDatabase db, {
  String deviceId = 'device-test',
}) => StaffDirectory(
  db: db,
  ids: const UuidV7Generator(),
  clock: const SystemClock(),
  deviceId: deviceId,
  hasher: const PinHasher(iterations: 10),
);

/// Session ouverte au nom de [staff] (l'écran de verrouillage est passé).
Override signedInAs(StaffMemberRow staff) =>
    currentStaffProvider.overrideWith(() => _SignedIn(staff));

class _SignedIn extends CurrentStaff {
  _SignedIn(this._staff);

  final StaffMemberRow _staff;

  @override
  StaffMemberRow? build() => _staff;
}

/// Se connecte sur l'écran de verrouillage avec le PIN de [staff].
Future<void> signInWithPin(
  WidgetTester tester,
  StaffMemberRow staff, {
  String pin = testOwnerPin,
}) async {
  await tester.tap(find.byKey(Key('signin-${staff.id}')));
  await tester.pumpAndSettle();
  await enterPin(tester, pin);
}

/// Saisit [pin] sur le pavé numérique affiché, puis valide.
Future<void> enterPin(WidgetTester tester, String pin) async {
  for (final digit in pin.split('')) {
    await tester.tap(find.byKey(Key('pin-digit-$digit')).last);
  }
  await tester.pump();
  await tester.tap(find.byKey(const Key('pin-ok')).last);
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pumpAndSettle();
}
