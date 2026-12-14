# Gestia

Caisse (POS) et CRM **offline-first** pour restaurants au Cameroun. Chaque appareil fonctionne sans internet ; les appareils d'un même restaurant se synchronisent sur le réseau local, puis (à venir) avec le cloud.

## Modules V1

| Module | Rôle | État |
|---|---|---|
| Caisse | Prise de commande, encaissement (espèces, Mobile Money), tickets | Prise de commande hors ligne, envoi en cuisine et encaissement espèces en place ; Mobile Money à venir |
| Cuisine | Écran de préparation des lignes de commande | Écran cuisine (KDS) en place : bons en direct par ticket/table, avancement plat par plat ou par bon, alerte de retard |
| Stocks | Articles, mouvements, fiches techniques | Schéma en place, écran à venir |
| Carte | Catégories, plats et prix, variantes, options et suppléments, ruptures, import | Écran « Carte » réservé au gérant et au propriétaire (ruptures aussi pour la caisse et la cuisine) ; variantes et options choisies à la caisse ; coût matière et alerte de stock depuis les fiches techniques ; import depuis un tableur ; changements de prix et retraits au journal d'audit. Voir ADR 0011 |
| Clients | Fichier clients, fidélité | Fichier clients, fidélité et messagerie (fournisseur factice) livrés |
| Personnel | Rôles et codes PIN | Schéma en place, écran à venir |
| Hôtel | Gestia Hôtel : chambres, planning, réservations, arrivées et départs, note unique, ménage | Chambres et tarifs, planning sur 14 nuits, réservations avec acomptes et blocage de la surréservation (ADR 0008) ; ménage et état des chambres, tâches sur téléphone (ADR 0009) ; arrivée avec fiche de police, tickets de la caisse « Sur la chambre », note unique imprimable et départ soldé (ADR 0008) ; rapports hôteliers à venir |
| Rapports | Tableau de bord du propriétaire, factures et avoirs, clôture Z, journal d'audit | Rapports par jour, article, paiement, employé et annulations ; factures conformes (numérotation continue, TVA 19,25 %, PDF et ticket thermique, file DGI) ; avoirs numérotés liés à la facture (remboursement espèces ou Mobile Money, retour en stock, reprise des points) ; rapport Z de clôture séquentiel et inaltérable avec comptage de caisse ; journal d'audit chaîné SHA-256 ; suivi à distance (cloud simulé). Voir ADR 0006 et 0007 |

Les montants sont des entiers en **XAF** (pas de sous-unité).

## Prérequis

- Flutter 3.50 / Dart 3.14
- Pour Linux : paquets de développement GTK habituels de Flutter ; pour Windows/macOS/Android : toolchains Flutter correspondantes (`flutter doctor`)

## Démarrage

```bash
flutter pub get
dart run build_runner build          # génère les fichiers *.g.dart (non versionnés)
flutter run -d linux                 # ou windows | macos | chrome | <id Android>
```

Les fichiers `*.g.dart` ne sont pas commités : relancer `build_runner` après un `pub get` ou une modification des tables.

### Web

Le web exige `web/sqlite3.wasm` et `web/drift_worker.js`, issus des versions de GitHub des projets `sqlite3` et `drift` correspondant aux versions de `pubspec.lock`. Téléchargement automatisé en CI : à venir.

## Tests et qualité

```bash
flutter test
dart analyze
dart format .
```

Lint : `very_good_analysis` avec `strict-casts`, `strict-inference`, `strict-raw-types`.

## Structure

```
lib/
  main.dart
  app/            routeur, shell, thème
  core/           database, ids, time, device, sync, ui, providers
  features/<module>/{domain,data,presentation}
test/             miroir de lib/ ; test/drift = tests de migration générés
drift_schemas/    instantanés versionnés du schéma
docs/             documentation
```

## Documentation

- [Architecture](docs/architecture.md)
- [Base de données](docs/database.md)
- [Synchronisation](docs/sync.md)
- [Installer les versions de test](docs/installation-test.md)
- Décisions : [ADR 0001](docs/adr/0001-flutter-multiplateforme.md), [0002](docs/adr/0002-sqlite-drift-offline-first.md), [0003](docs/adr/0003-reseau-local-mdns-websocket.md), [0004](docs/adr/0004-identifiants-uuid-v7.md), [0008](docs/adr/0008-gestia-hotel.md), [0009](docs/adr/0009-menage-etat-des-chambres.md)
- [Contribuer](CONTRIBUTING.md)
