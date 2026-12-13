import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:material_ui/material_ui.dart';

/// Pastille « hors ligne » : la caisse travaille sur sa base locale et
/// indique combien de modifications attendent la synchronisation.
///
/// Le réseau local n'est pas encore branché : l'appareil est toujours
/// considéré hors ligne.
class SyncStatusIndicator extends ConsumerWidget {
  const SyncStatusIndicator({this.compact = false, super.key});

  /// Affiche seulement l'icône et le nombre (téléphone).
  final bool compact;

  static String label(int pending) => switch (pending) {
    0 => 'Hors ligne · tout est enregistré',
    1 => 'Hors ligne · 1 modification en attente de synchro',
    _ => 'Hors ligne · $pending modifications en attente de synchro',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingSyncCountProvider).value ?? 0;
    final text = label(pending);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Tooltip(
        message:
            'Les ventes sont enregistrées sur cet appareil et seront '
            'synchronisées dès que le réseau local sera disponible.',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1E0),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 16, color: Color(0xFF8A4100)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  compact ? '$pending' : text,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF8A4100),
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
