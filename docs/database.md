# Base de données

SQLite locale sur chaque appareil, via drift. Schéma **v14** (`AppDatabase.latestSchemaVersion`). Les tables sont déclarées dans chaque module et assemblées dans `lib/core/database/app_database.dart`.

## Tables (v14)

| Table | Module | Rôle |
|---|---|---|
| `local_settings` | core | Réglages propres à l'appareil (ex. `device_id`), jamais synchronisés |
| `devices` | core | Appareils du restaurant et leur rôle (`posServer`, `pos`, `kitchen`, `mobile`) |
| `sync_outbox` | core | Journal des modifications à synchroniser |
| `staff_members` | staff | Personnel, rôle, `pinHash` (jamais de PIN en clair), `isActive` |
| `menu_categories` | menu | Catégories de la carte, `sortOrder` |
| `menu_items` | menu | Articles : `priceXaf` >= 0 (pour un article à variantes : la moins chère), disponibilité (rupture), envoi en cuisine, `description` et `sortOrder` (v14) |
| `menu_item_variants` | menu | Variantes d'un article avec leur prix (Demi / Entier, 33 cl / 65 cl), disponibilité, ordre (v14) |
| `menu_option_groups` | menu | Groupes d'options partagés (accompagnement, suppléments, cuisson) : `minSelect` >= 0, `maxSelect` >= 1 (v14) |
| `menu_options` | menu | Choix d'un groupe, supplément `priceDeltaXaf` >= 0, disponibilité, ordre (v14) |
| `menu_item_option_groups` | menu | Groupes proposés par un article ; identifiant `<article>:<groupe>`, un lien retiré puis remis reprend la même ligne (v14) |
| `dining_tables` | menu | Tables de la salle |
| `customers` | customers | Clients : nom, téléphone (E.164, unique parmi les clients actifs), notes, `marketingConsent` et `consentUpdatedAt` (v6). `loyaltyPoints` est obsolète depuis v6 (repris dans le journal, plus écrit) |
| `orders` | pos | Commandes : ticket (`C1-0042`), statut, type, table, client, serveur, `totalXaf` |
| `order_lines` | pos | Lignes : snapshot nom/prix, quantité > 0, statut cuisine, `sentToKitchenAt` (v2) |
| `payments` | pos | Paiements : méthode, `amountXaf` > 0, référence Mobile Money |
| `stock_items` | inventory | Ingrédients : unité (figée), seuil d'alerte, `unitCostXaf` (v5) |
| `stock_movements` | inventory | Mouvements en ajout seul : `delta`, motif (`purchase`, `sale`, `waste`, `adjustment`, `inventory`), commande liée, `inventoryCountId` et `note` (v5) |
| `recipe_lines` | inventory | Fiche technique : ingrédient consommé par article vendu |
| `mobile_money_transactions` | payments | Demandes et confirmations Orange Money / MTN MoMo, toujours liées à un ticket (v4) |
| `inventory_counts` | inventory | Inventaires physiques (v5) |
| `inventory_count_lines` | inventory | Stock théorique figé et stock compté par ingrédient (v5) |
| `loyalty_transactions` | customers | Journal des points en ajout seul : `kind` (`earn`, `redeem`, `adjustment`), `points` signés, ticket lié (v6) |
| `audit_entries` | audit | Journal d'audit en ajout seul (v7) : `sequence` continue et chaîne SHA-256 (`previous_hash`, `hash`) par appareil, action, montant, motif, détails JSON. Modification et suppression refusées par déclencheurs |
| `business_profiles` | invoicing | Identité légale (v7), ligne `main` : raison sociale, NIU, RCCM, adresse, régime fiscal (`flat`, `simplified`, `real`) |
| `invoices` | invoicing | Factures (v7) : série d'appareil + séquence continue (`FC1-000001`), ticket ou séjour (`reservation_id`, v13, exactement l'un des deux, une facture par séjour), totaux HT / TVA / TTC, contenu figé (JSON canonique) scellé par `content_hash` chaîné. Modification et suppression refusées par déclencheurs |
| `credit_notes` | invoicing | Avoirs (v8) : série + séquence continue (`AC1-000001`), facture et ticket liés, responsable (`authorized_by`), motif, moyen de remboursement, retour en stock, totaux HT / TVA / TTC, contenu figé scellé et chaîné. Modification et suppression refusées par déclencheurs |
| `z_reports` | closing | Rapports Z de clôture (v8) : série + séquence continue (`ZC1-000001`), période, auteur, ventes nettes, espèces attendues et comptées, grand total perpétuel, contenu figé scellé et chaîné. Modification et suppression refusées |
| `z_report_items` | closing | Pièces couvertes par un Z (`orders`, `credit_notes` ou, depuis v13, `reservation_payments`), propre à l'appareil qui clôture, **jamais synchronisée** (v8). Un ticket lié, ses lignes et ses paiements deviennent inaltérables |
| `e_invoice_submissions` | invoicing | File de transmission DGI propre à l'appareil, **jamais synchronisée** (v7) : statut, essais, référence plateforme |
| `room_types` | hotel | Types de chambres (v9) : nom, `nightlyRateXaf` >= 0, `capacity` > 0 |
| `rooms` | hotel | Chambres (v9) : numéro unique parmi les chambres actives, type, étage, remarques. Retrait logique (`deletedAt`) refusé tant qu'une réservation l'occupe |
| `reservations` | hotel | Réservations (v9) : numéro `R<préfixe>-0001`, chambre, client CRM lié par le téléphone, `arrivalDate` incluse et `departureDate` exclue (jours à minuit UTC), adultes, enfants, statut (`confirmed`, `checkedIn`, `checkedOut`, `cancelled`, `noShow`), canal, tarif par nuit figé |
| `guest_registrations` | hotel | Fiche de police (v11), une par réservation (même identifiant) : nom, nationalité, pièce d'identité (`nationalId`, `passport`, `residencePermit`, `drivingLicence`, `other`) et numéro, naissance, profession, domicile, provenance, destination |
| `room_charges` | hotel | Tickets de la caisse mis sur la chambre, en ajout seul (v11) : réservation, ticket (unique), montant. Le ticket est payé avec la méthode `roomCharge` |
| `channel_feeds` | channels | Liens iCal chambre ↔ canal de vente (v12) : chambre, canal (`bookingCom`, `expedia`…), lien d'import `https` facultatif, jeton secret d'export, état de la dernière synchro (`lastSyncAt`, `lastError`, `failureCount`, `nextAttemptAt`, propres à l'appareil qui importe) |
| `channel_bookings` | channels | Réservation créée à partir d'un événement iCal (v12) : lien, `externalUid` du canal (unique par lien), réservation |
| `reservation_payments` | hotel | Acomptes en ajout seul (v9) : moyen, `amountXaf` > 0, référence Mobile Money obligatoire. Modification et suppression refusées par déclencheurs |
| `room_statuses` | housekeeping | État de ménage d'une chambre (v10), une ligne par chambre (identifiant = celui de la chambre) : `ready`, `dirty`, `cleaning`, `outOfService` (motif). Sans ligne : prête. Un départ postérieur au dernier changement rend la chambre sale |
| `housekeeping_tasks` | housekeeping | Tâches de ménage (v10) : chambre, jour (minuit UTC), nature (`departure`, `stayOver`, `deepClean`), statut (`pending`, `inProgress`, `done`, `cancelled`), personne, remarques, début et fin |
| `outbound_messages` | customers | File SMS / WhatsApp propre à l'appareil, **jamais synchronisée** : canal, finalité (`transactional`, `marketing`), statut, essais (v6) |

## Conventions

- **SyncColumns** (sauf `local_settings` et `sync_outbox`) : `id` (UUID v7, texte), `createdAt`, `updatedAt`, `deletedAt` (nullable), `originDeviceId`.
- **Suppression logique** : on renseigne `deletedAt` ; les suppressions peuvent ainsi se propager.
- **Dates** : stockées en texte ISO-8601 (`store_date_time_values_as_text` dans `build.yaml`).
- **Argent** : entiers en XAF, colonnes `*Xaf`. Jamais de flottants.
- **Snapshots** : `order_lines` copie `nameSnapshot` et `unitPriceXaf` ; l'historique ne change pas si la carte change. Depuis v14, le libellé copié porte la variante et les options choisies (`Poulet DG (Entier) + Plantain`) et le prix leurs suppléments.
- **Stock** : la quantité = somme des `stock_movements.delta`. Pas de compteur partagé, donc pas de conflit. L'encaissement d'un ticket (espèces ou Mobile Money) déduit fiche technique × quantité vendue (mouvements `sale`, une seule fois par ticket). Un inventaire fige le stock théorique, enregistre le compté et corrige l'écart par un mouvement `inventory` : l'écart non expliqué est le coulage.
- **Fidélité** : le solde = somme de `loyalty_transactions.points`. 1 point par tranche de 100 FCFA payés, 1 point = 2 FCFA, utilisable dès 50 points (`LoyaltyProgram`). Les points utilisés sont enregistrés comme un paiement `loyalty` du ticket (la somme des paiements reste égale au total) et ne rapportent pas de points.
- **Données personnelles** : un message `marketing` exige `customers.marketingConsent` ; la date du consentement est conservée. Les messages ne quittent pas l'appareil qui les a créés.
- **Avoirs et clôtures** : une facture se corrige uniquement par un avoir. Un ticket couvert par un rapport Z ne change plus (déclencheurs `trg_orders_z_locked_*`, `trg_payments_z_locked_*`, `trg_order_lines_z_locked_*`) ; seul `kitchen_status` d'une ligne peut encore évoluer. Voir ADR 0007.
- **Inaltérabilité** : `audit_entries`, `invoices`, `credit_notes`, `z_reports` et `z_report_items` sont protégées par des déclencheurs `BEFORE UPDATE/DELETE` (`RAISE(ABORT)`) ; la synchro ne réécrit jamais une ligne existante de ces tables. Voir ADR 0006.
- **Réservations** : une chambre ne porte qu'une réservation `confirmed` ou `checkedIn` par nuit (arrivée incluse, départ exclu : un départ et une arrivée le même jour sont permis). Vérifié à la saisie et, pour les réservations faites hors ligne sur deux appareils, par la caisse serveur qui garde la première reçue. Voir ADR 0008.
- **Note de séjour** : hébergement (nuits × tarif figé) + tickets mis sur la chambre (`room_charges`) − paiements de la réception (`reservation_payments`). Le départ exige une note soldée. Après le départ, la note donne une facture conforme (v13) ; ses tickets ne se facturent plus à part. Les paiements de la réception entrent dans le Z suivant. Voir ADR 0010.
- **Clés étrangères** activées (`PRAGMA foreign_keys = ON` à l'ouverture).
- Énumérations stockées par nom (`textEnum`).

## Historique des versions

| Version | Changement |
|---|---|
| v1 | Schéma initial |
| v2 | `order_lines.sent_to_kitchen_at` : une ligne envoyée en cuisine est figée (ni réduite ni supprimée depuis la caisse) |
| v3 | Réseau local : `sync_outbox.origin_device_id`, table `sync_inbox` |
| v4 | Table `mobile_money_transactions` et index `idx_momo_tx_order`, `idx_momo_tx_status` |
| v5 | Stocks : `stock_items.unit_cost_xaf`, `stock_movements.inventory_count_id` et `note`, tables `inventory_counts` et `inventory_count_lines`, index `idx_recipe_lines_menu_item`, `idx_stock_movements_order`, `idx_count_lines_count`. Ajouts seulement |
| v6 | Clients et fidélité : `customers.marketing_consent` et `consent_updated_at`, tables `loyalty_transactions` et `outbound_messages`, index `idx_orders_customer`, `idx_loyalty_customer`, `idx_loyalty_order`, `idx_messages_status`. Les soldes `customers.loyalty_points` non nuls sont repris en écritures `adjustment` d'identifiant `v6-<client>` (identique sur chaque appareil). Ajouts seulement |
| v7 | Audit, facturation et rapports : tables `audit_entries`, `business_profiles`, `invoices`, `e_invoice_submissions`, index `idx_audit_device_seq` (unique), `idx_audit_created`, `idx_invoices_series_seq` (unique), `idx_invoices_order`, `idx_orders_closed_at`, déclencheurs `trg_audit_entries_no_update/delete`, `trg_invoices_no_update/delete`. Ajouts seulement |
| v8 | Avoirs et clôture Z : tables `credit_notes`, `z_reports`, `z_report_items`, index `idx_credit_notes_series_seq` (unique), `idx_credit_notes_invoice`, `idx_z_reports_series_seq` (unique), `idx_z_report_items_report`, déclencheurs d'inaltérabilité des nouvelles tables et de verrouillage des tickets clôturés. Nouvelles valeurs d'énumération : `stock_movements.reason` = `returned`, `loyalty_transactions.kind` = `reversal`, `audit_entries.action` = `zReportClosed`. Ajouts seulement |
| v9 | Gestia Hôtel : tables `room_types`, `rooms`, `reservations`, `reservation_payments`, index `idx_rooms_type`, `idx_reservations_room_dates`, `idx_reservations_customer`, `idx_reservations_reference`, `idx_reservation_payments_reservation`, déclencheurs `trg_reservation_payments_no_update/delete`. Nouvelle valeur d'énumération : `audit_entries.action` = `reservationCancelled`. Ajouts seulement |
| v10 | Ménage et état des chambres : tables `room_statuses`, `housekeeping_tasks`, index `idx_room_statuses_room` (unique), `idx_housekeeping_tasks_day`, `idx_housekeeping_tasks_staff`. Nouvelles valeurs d'énumération : `audit_entries.action` = `roomOutOfService`, `roomBackInService` ; `staff_members.role` = `housekeeper`. Ajouts seulement |
| v11 | Séjour : `reservations.checked_in_at` et `checked_out_at`, tables `guest_registrations` et `room_charges`, index `idx_guest_registrations_reservation` (unique), `idx_room_charges_reservation`, `idx_room_charges_order` (unique), déclencheurs `trg_room_charges_no_update/delete`. Nouvelle valeur d'énumération : `payments.method` = `roomCharge`. Ajouts seulement |
| v12 | Canaux de vente : tables `channel_feeds`, `channel_bookings`, index `idx_channel_feeds_room`, `idx_channel_bookings_uid` (unique), `idx_channel_bookings_reservation`. Ajouts seulement |
| v13 | Facture de séjour : `invoices.order_id` facultatif, `invoices.reservation_id`, contrainte `CHECK` (ticket ou séjour), index `idx_invoices_reservation` (unique). Table `invoices` reconstruite par drift (données, index et déclencheurs conservés) |

## Index

`idx_customers_phone`, `idx_orders_status`, `idx_order_lines_order`, `idx_order_lines_kitchen`, `idx_payments_order`, `idx_stock_movements_item`, `idx_sync_outbox_pending` (sur `synced_at`), `idx_momo_tx_order`, `idx_momo_tx_status`, `idx_recipe_lines_menu_item`, `idx_stock_movements_order`, `idx_count_lines_count`, `idx_orders_customer`, `idx_loyalty_customer`, `idx_loyalty_order`, `idx_messages_status`, `idx_audit_device_seq`, `idx_audit_created`, `idx_invoices_series_seq`, `idx_invoices_order`, `idx_orders_closed_at`, `idx_credit_notes_series_seq`, `idx_credit_notes_invoice`, `idx_z_reports_series_seq`, `idx_z_report_items_report`, `idx_rooms_type`, `idx_reservations_room_dates`, `idx_reservations_customer`, `idx_reservations_reference`, `idx_reservation_payments_reservation`, `idx_room_statuses_room`, `idx_housekeeping_tasks_day`, `idx_housekeeping_tasks_staff`, `idx_guest_registrations_reservation`, `idx_room_charges_reservation`, `idx_room_charges_order`, `idx_invoices_reservation`. Créés dans `onCreate` via `_createIndexes`.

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
| v14 | Gestion de la carte : `menu_items.description` et `sort_order`, tables `menu_item_variants`, `menu_option_groups`, `menu_options`, `menu_item_option_groups`, index `idx_menu_items_category`, `idx_menu_item_variants_item`, `idx_menu_options_group`, `idx_menu_item_option_groups_item`. Nouvelles valeurs d'énumération : `audit_entries.action` = `menuPriceChanged`, `menuItemRemoved`. Ajouts seulement |
