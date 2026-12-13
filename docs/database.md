# Base de données

SQLite locale sur chaque appareil, via drift. Schéma **v4** (`AppDatabase.latestSchemaVersion`). Les tables sont déclarées dans chaque module et assemblées dans `lib/core/database/app_database.dart`.

## Tables (v4)

| Table | Module | Rôle |
|---|---|---|
| `local_settings` | core | Réglages propres à l'appareil (ex. `device_id`), jamais synchronisés |
| `devices` | core | Appareils du restaurant et leur rôle (`posServer`, `pos`, `kitchen`, `mobile`) |
| `sync_outbox` | core | Journal des modifications à synchroniser |
| `staff_members` | staff | Personnel, rôle, `pinHash` (jamais de PIN en clair), `isActive` |
| `menu_categories` | menu | Catégories de la carte, `sortOrder` |
| `menu_items` | menu | Articles : `priceXaf` >= 0, disponibilité, envoi en cuisine |
| `dining_tables` | menu | Tables de la salle |
| `customers` | customers | Clients : nom, téléphone (E.164), notes, points de fidélité |
| `orders` | pos | Commandes : ticket (`C1-0042`), statut, type, table, client, serveur, `totalXaf` |
| `order_lines` | pos | Lignes : snapshot nom/prix, quantité > 0, statut cuisine, `sentToKitchenAt` (v2) |
| `payments` | pos | Paiements : méthode, `amountXaf` > 0, référence Mobile Money |
| `stock_items` | inventory | Articles de stock, unité, seuil d'alerte |
| `stock_movements` | inventory | Mouvements de stock (`delta`, motif, commande liée) |
| `recipe_lines` | inventory | Fiche technique : ingrédient consommé par article vendu |
| `mobile_money_transactions` | payments | Demandes et confirmations Orange Money / MTN MoMo, toujours liées à un ticket (v4) |

## Conventions

- **SyncColumns** (sauf `local_settings` et `sync_outbox`) : `id` (UUID v7, texte), `createdAt`, `updatedAt`, `deletedAt` (nullable), `originDeviceId`.
- **Suppression logique** : on renseigne `deletedAt` ; les suppressions peuvent ainsi se propager.
- **Dates** : stockées en texte ISO-8601 (`store_date_time_values_as_text` dans `build.yaml`).
- **Argent** : entiers en XAF, colonnes `*Xaf`. Jamais de flottants.
- **Snapshots** : `order_lines` copie `nameSnapshot` et `unitPriceXaf` ; l'historique ne change pas si la carte change.
- **Stock** : la quantité = somme des `stock_movements.delta`. Pas de compteur partagé, donc pas de conflit.
- **Clés étrangères** activées (`PRAGMA foreign_keys = ON` à l'ouverture).
- Énumérations stockées par nom (`textEnum`).

## Historique des versions

| Version | Changement |
|---|---|
| v1 | Schéma initial |
| v2 | `order_lines.sent_to_kitchen_at` : une ligne envoyée en cuisine est figée (ni réduite ni supprimée depuis la caisse) |
| v3 | Réseau local : `sync_outbox.origin_device_id`, table `sync_inbox` |
| v4 | Table `mobile_money_transactions` et index `idx_momo_tx_order`, `idx_momo_tx_status` |

## Index

`idx_customers_phone`, `idx_orders_status`, `idx_order_lines_order`, `idx_order_lines_kitchen`, `idx_payments_order`, `idx_stock_movements_item`, `idx_sync_outbox_pending` (sur `synced_at`), `idx_momo_tx_order`, `idx_momo_tx_status`. Créés dans `onCreate` via `_createIndexes`.

## Modifier le schéma

1. Modifier les tables (`features/*/data/*_tables.dart`, `core/database/tables`).
2. Incrémenter `AppDatabase.latestSchemaVersion`.
3. `dart run drift_dev make-migrations` : écrit l'instantané `drift_schemas/gestia/drift_schema_vN.json`, les fonctions d'étapes et les tests dans `test/drift/`.
4. Implémenter l'étape dans `_upgrade` à l'aide des étapes générées (`m.runMigrationSteps(...)`), y compris la transformation des données.
5. Compléter les tests de migration générés (`test/drift/`) pour vérifier les données migrées.
6. Si un index est ajouté ou modifié, l'ajouter aussi dans la migration.
7. Commiter `drift_schemas/` et les tests générés avec le changement.

La migration s'exécute dans une transaction avec clés étrangères désactivées, puis `PRAGMA foreign_key_check` ; toute violation annule la migration.

## Sauvegarde et retour arrière

`DatabaseBackupService` (plateformes natives) :

- `backupIfMigrationPending(file, targetVersion)` : avant l'ouverture, si la version stockée (`user_version`) est inférieure à la cible, copie la base avec `VACUUM INTO` (WAL inclus) vers `gestia_<horodatage>_v<N>-avant-v<M>.sqlite`.
- Rotation : les 10 dernières sauvegardes sont conservées.
- `listBackups()` liste les sauvegardes, de la plus récente à la plus ancienne.

**Retour arrière** : fermer la base, appeler `restore(backup, database)` (supprime `-wal`/`-shm`, remplace le fichier), puis relancer la version précédente de l'application. Il n'y a pas de scripts `down`.

La sauvegarde est déclenchée automatiquement au démarrage par `openGestiaConnection()` (`lib/core/database/connection/connection_native.dart`), avant l'ouverture de la base par drift.
