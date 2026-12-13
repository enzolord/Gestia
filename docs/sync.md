# Synchronisation

Deux niveaux : réseau local (V1) puis cloud PostgreSQL (à venir). Chaque appareil écrit d'abord dans sa base locale ; la synchro ne bloque jamais la vente.

## État

| Élément | État |
|---|---|
| Journal `sync_outbox` + `OutboxRecorder` | en place |
| Messages et encodage JSON (`sync_message.dart`) | en place, testés |
| Interfaces `LocalServiceDiscovery`, `LocalSyncServer`, `LocalSyncClient` | en place |
| Implémentation mDNS (`_gestia._tcp`) et serveur/client WebSocket | à venir |
| Application des changements reçus, résolution de conflits | à venir |
| Synchro cloud PostgreSQL | à venir |

## Transactional outbox

Chaque écriture métier appelle `OutboxRecorder.record(...)` **dans la même transaction** : table, `entityId`, opération (`upsert` / `delete`) et `payload` JSON. Aucune vente ne peut être perdue entre l'écriture locale et la synchro.

- `pending({limit = 500})` : entrées avec `syncedAt` nul, par `seq` croissant.
- `markSynced(seqs)` : renseigne `syncedAt` après accusé de réception.

## Protocole (WebSocket, JSON)

Enveloppe : `{"v": 1, "type": "...", "payload": {...}}`. Une version inconnue ou un type inconnu lève une `FormatException`.

| Type | Contenu | Rôle |
|---|---|---|
| `hello` | `deviceId`, `schemaVersion` | Présentation à la connexion ; synchro seulement si les schémas sont identiques |
| `changes` | `changes[]` : `seq`, `table`, `entityId`, `op`, `data` | Envoi d'un lot de modifications |
| `ack` | `seqs[]` | Le destinataire confirme les `seq` appliqués ; l'émetteur les marque synchronisés |

Flux : `hello` -> chaque côté pousse ses `changes` -> `ack`. L'application doit être idempotente (une entrée rejouée ne change rien).

## Conflits (V1)

- Entités modifiables : **dernier écrit gagne** sur `updatedAt`.
- Données en ajout seul (`stock_movements`, `payments`) : jamais modifiées, seulement insérées ; pas de conflit possible.
- Suppression : logique (`deletedAt`), propagée comme un `upsert`.
- Numéros de ticket préfixés par l'appareil pour éviter les collisions hors ligne.

## Feuille de route

1. mDNS + serveur/client WebSocket (réseau local).
2. Application des changements entrants, idempotence, rattrapage à la reconnexion.
3. Gestion de l'horloge des appareils (dérive) pour le LWW.
4. Synchro de la caisse principale vers PostgreSQL cloud.
5. Migration de schéma coordonnée entre appareils.
