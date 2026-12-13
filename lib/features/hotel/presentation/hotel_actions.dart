import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/features/hotel/domain/hotel.dart';
import 'package:gestia/features/hotel/presentation/hotel_providers.dart';
import 'package:material_ui/material_ui.dart';

/// Exécute une action hôtel et affiche l'erreur métier éventuelle.
/// Renvoie `true` si l'action a réussi.
Future<bool> runHotelAction(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(HotelRepository repository) action, {
  String? success,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final repository = await ref.read(hotelRepositoryProvider.future);
    await action(repository);
    if (success != null) {
      messenger.showSnackBar(SnackBar(content: Text(success)));
    }
    return true;
  } on HotelException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
    return false;
  }
}

/// Lit un entier saisi (montant FCFA, nombre) ; `null` si vide ou invalide.
int? parseInt(String text) => int.tryParse(text.replaceAll(RegExp(r'\s'), ''));

const _months = [
  'janv.',
  'févr.',
  'mars',
  'avr.',
  'mai',
  'juin',
  'juil.',
  'août',
  'sept.',
  'oct.',
  'nov.',
  'déc.',
];

const _weekdays = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];

/// `13 déc.`
String formatDay(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// `sam.`
String formatWeekday(DateTime d) => _weekdays[d.weekday - 1];

/// `13 déc. → 15 déc. (2 nuits)`
String formatStay(Reservation r) {
  final n = r.stay.nights;
  return '${formatDay(r.stay.arrival)} → ${formatDay(r.stay.departure)} '
      '($n nuit${n > 1 ? 's' : ''})';
}
