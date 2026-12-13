import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gestia/core/providers.dart';
import 'package:gestia/features/network/network_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Pastille d'état du réseau local. Hors ligne, la caisse travaille sur sa
/// base locale et indique combien de modifications attendent la synchro.
/// Un appui ouvre les réglages du réseau local.
class SyncStatusIndicator extends ConsumerWidget {
  const SyncStatusIndicator({this.compact = false, super.key});

  /// Route des réglages du réseau local.
  static const networkPath = '/reseau';

  /// Affiche seulement l'icône et le nombre (téléphone).
  final bool compact;

  static String label(int pending) => switch (pending) {
    0 => 'Hors ligne · tout est enregistré',
    1 => 'Hors ligne · 1 modification en attente de synchro',
    _ => 'Hors ligne · $pending modifications en attente de synchro',
  };

  static String connectedLabel(int pending) => switch (pending) {
    0 => 'Connecté · tout est synchronisé',
    1 => 'Connecté · 1 modification en cours d’envoi',
    _ => 'Connecté · $pending modifications en cours d’envoi',
  };

  static String serverLabel(int peers) => switch (peers) {
    0 => 'Caisse serveur · aucun appareil connecté',
    1 => 'Caisse serveur · 1 appareil connecté',
    _ => 'Caisse serveur · $peers appareils connectés',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(pendingSyncCountProvider).value ?? 0;
    final network = ref.watch(networkControllerProvider);
    final (text, short, icon, online) = switch (network.phase) {
      NetworkPhase.serving => (
        serverLabel(network.peers.length),
        '${network.peers.length}',
        Icons.router,
        true,
      ),
      NetworkPhase.connected => (
        connectedLabel(pending),
        '$pending',
        Icons.wifi,
        true,
      ),
      _ => (label(pending), '$pending', Icons.cloud_off, false),
    };
    final foreground = online
        ? const Color(0xFF0B5E3A)
        : const Color(0xFF8A4100);
    return Semantics(
      label: text,
      button: true,
      excludeSemantics: true,
      child: Tooltip(
        message: online
            ? 'Synchronisation en direct sur le réseau local.'
            : 'Les ventes sont enregistrées sur cet appareil et seront '
                  'synchronisées dès que le réseau local sera disponible.',
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => context.push(networkPath),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: online ? const Color(0xFFE3F4EA) : const Color(0xFFFFF1E0),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    compact ? short : text,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
