import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Produit Gestia exécuté : le restaurant et l'hôtel sont deux applications
/// distinctes, qui partagent seulement le socle technique (base, synchro,
/// facturation, audit, paiements, design).
///
/// Chaque produit a son nom, son logo, sa propre base locale et ses propres
/// ports réseau : un appareil de l'hôtel ne voit jamais la caisse du
/// restaurant, et inversement.
enum GestiaEdition {
  restaurant(
    displayName: 'Gestia',
    logoAsset: 'assets/branding/logo.png',
    databaseName: 'gestia',
    syncPort: 47600,
    discoveryPort: 47601,
    serverLabel: 'caisse',
  ),
  hotel(
    displayName: 'Gestia Hôtel',
    logoAsset: 'assets/branding/hotel/logo.png',
    databaseName: 'gestia_hotel',
    syncPort: 47610,
    discoveryPort: 47611,
    serverLabel: 'réception',
  );

  GestiaEdition({
    required this.displayName,
    required this.logoAsset,
    required this.databaseName,
    required this.syncPort,
    required this.discoveryPort,
    required this.serverLabel,
  });

  /// Nom affiché (barre de titre, fenêtre, documents).
  final String displayName;

  /// Logo affiché dans l'application.
  final String logoAsset;

  /// Nom de la base locale (fichier SQLite ou base du navigateur).
  final String databaseName;

  /// Port TCP du serveur de synchronisation.
  final int syncPort;

  /// Port UDP de l'annonce du serveur sur le Wi-Fi.
  final int discoveryPort;

  /// Poste qui héberge la synchronisation, pour les messages.
  final String serverLabel;
}

/// Produit en cours. Remplacé par `main_hotel.dart` pour Gestia Hôtel.
final editionProvider = Provider<GestiaEdition>(
  (ref) => GestiaEdition.restaurant,
);
