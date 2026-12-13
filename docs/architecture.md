# Architecture

## Couches

```
presentation  ──►  domain  ◄──  data
 (widgets,         (entités,     (tables drift,
  providers)        règles)       dépôts)
```

- **domain** : Dart pur (entités, enums, règles comme `order_totals.dart`). Aucune dépendance à Flutter, drift ou au réseau.
- **data** : implémente les interfaces du domaine avec drift (ex. `DriftCustomerRepository`) et déclare les tables du module.
- **presentation** : pages et providers Riverpod ; dépend du domaine, jamais directement de drift.

## Organisation (feature-first)

```
lib/features/<module>/{domain,data,presentation}
```

Modules : `pos`, `kitchen`, `inventory`, `customers`, `menu`, `staff`, `hotel`, `housekeeping` (selon les besoins, certaines couches n'existent pas encore).

`lib/core` : transverse, sans logique métier.

| Dossier | Contenu |
|---|---|
| `database` | `AppDatabase` (point de composition des tables des modules), connexions native/web, `DatabaseBackupService`, `OutboxRecorder`, tables système |
| `ids` | `IdGenerator` / `UuidV7Generator` |
| `time` | `Clock` / `SystemClock` (injectable pour les tests) |
| `device` | `DeviceIdentity` : identifiant stable de l'appareil |
| `sync` | Protocole, moteurs serveur/client, application des changements et règles anti-fraude, transport WebSocket + annonce UDP (`transport/`) |
| `ui` | Widgets partagés (ex. `ModulePlaceholder`) |
| `providers.dart` | Fournisseurs Riverpod transverses |

`lib/app` : `router.dart` (go_router), `shell.dart` (navigation), `theme.dart`, `app.dart`. Les imports Material se font via `package:material_ui`.

## Règles de dépendance

1. `domain` n'importe ni `data`, ni `presentation`, ni Flutter.
2. Un module n'importe pas la couche `data` ou `presentation` d'un autre module ; il passe par le `domain` ou `core`.
3. Exception : `core/database/app_database.dart` importe les tables de `features/*/data` pour les assembler.
4. Le métier ne dépend jamais du transport : il utilise les interfaces de `core/sync`.

## Tests et surcharge des providers

Tous les services transverses sont des providers, remplaçables via `overrides` :

```dart
ProviderScope(
  overrides: [
    databaseProvider.overrideWithValue(AppDatabase(NativeDatabase.memory())),
    clockProvider.overrideWithValue(FixedClock(DateTime.utc(2026))),
  ],
  child: const GestiaApp(),
)
```

`test/helpers/test_database.dart` fournit une base en mémoire.

## Appareils sur le réseau local

La caisse principale (PC) héberge le serveur local. Les autres appareils la découvrent par annonce UDP (ou adresse saisie) et se connectent en WebSocket. Chacun garde sa propre base SQLite. Rôle et code réseau se règlent dans l'écran « Réseau local » (module `features/network`). Détails : [sync.md](sync.md).

```mermaid
flowchart LR
  subgraph LAN["Réseau local du restaurant (sans internet)"]
    S["PC caisse principale<br/>SQLite + serveur WebSocket<br/>annonce _gestia._tcp"]
    C2["Caisse secondaire<br/>SQLite"]
    K["Écran cuisine<br/>SQLite"]
    M["Mobile serveur<br/>SQLite"]
    C2 <-->|WebSocket| S
    K <-->|WebSocket| S
    M <-->|WebSocket| S
  end
  S -.->|"à venir : synchro différée"| Cloud[("PostgreSQL cloud")]
```
