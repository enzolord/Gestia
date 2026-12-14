# Synchronisation

Deux niveaux : réseau local (V1) puis cloud PostgreSQL (à venir). Chaque appareil écrit d'abord dans sa base locale ; la synchro ne bloque jamais la vente.

## État

| Élément | État |
|---|---|
| Journal `sync_outbox` + `OutboxRecorder` | en place |
| Protocole versionné (`sync_message.dart`) | en place, testé |
| Serveur WebSocket sur la caisse principale, clients (tablettes, cuisine, caisses secondaires) | en place |
| Découverte automatique (annonce UDP) + adresse manuelle de secours | en place |
| Application des changements reçus, idempotence, rattrapage, file d'attente | en place |
| Règles anti-fraude appliquées par la caisse serveur | en place |
| Réglages (écran « Réseau local », ouvert depuis la pastille d'état) | en place |
| Écran cuisine (KDS) branché sur les lignes synchronisées | en place |
| Synchro cloud PostgreSQL | à venir |

## Topologie

Le PC de la caisse principale (rôle **serveur**) héberge un serveur WebSocket (`ws://<ip>:47600/gestia/sync`) et s'annonce toutes les 2 s par diffusion UDP (port 47601). Les autres appareils (rôle **appareil connecté**) l'écoutent et s'y connectent, sans saisie d'IP ni internet. Si le routeur bloque la diffusion, on saisit l'adresse de la caisse dans les réglages.

La caisse serveur est le point central : elle fait foi, relaie à chacun les modifications des autres et tient le journal commun. Sa panne coupe la synchro, pas la vente.

## Sécurité

- **Code réseau** du restaurant, identique sur tous les appareils (4 caractères minimum). Sans lui la caisse refuse l'appareil (`reject` `badNetworkKey`). Comparaison en temps constant.
- Le trafic n'est pas chiffré en V1 (Wi-Fi du restaurant supposé protégé par WPA2) ; TLS avec certificat épinglé est prévu.

## Journal (transactional outbox)

Chaque écriture métier appelle `OutboxRecorder.record(...)` **dans la même transaction**. Aucune vente ne peut être perdue entre l'écriture locale et la synchro.

- Sur un appareil connecté : `pending()` = modifications locales non confirmées ; `markSynced` après `ack`.
- Sur la caisse serveur : le journal est aussi le **journal commun**. Chaque modification acceptée d'un appareil y est inscrite avec `originDeviceId` (relais). Chaque appareil garde son curseur (`sync_server_cursor` = `<id serveur>:<seq>`) et reçoit à la reconnexion tout ce qui suit, sauf ses propres modifications.
- `sync_inbox` : modifications reçues pas encore applicables (ex. une ligne arrivée avant sa commande, clé étrangère manquante). Rejouées après chaque lot, 50 tentatives au plus.

## Protocole (WebSocket, JSON)

Enveloppe figée : `{"v": 1, "type": "...", "payload": {...}}`. Une enveloppe d'une autre version lève une `FormatException`.

| Type | Sens | Contenu |
|---|---|---|
| `hello` | appareil → caisse | `deviceId`, `schemaVersion`, `minProtocol`, `maxProtocol`, `appVersion`, `networkKey`, `cursor` |
| `welcome` | caisse → appareil | `serverDeviceId`, `protocol` retenu, `schemaVersion`, `appVersion` |
| `reject` | caisse → appareil | `code` (`badNetworkKey`, `protocolMismatch`, `invalidHello`), `reason` lisible ; puis fermeture |
| `changes` | les deux sens | `changes[]` : `seq`, `table`, `entityId`, `op`, `data` (`seq = 0` : correction hors journal) |
| `ack` | les deux sens | `seqs[]` traités, `rejected[]` : `{seq, reason}` refusés par la caisse |

Flux : `hello` → `welcome` → la caisse envoie le rattrapage puis le direct, l'appareil pousse son journal par lots de 200 (un lot en vol à la fois) → `ack`.

## Versions différentes de l'application

- **Protocole négocié** : chaque appareil annonce l'intervalle qu'il comprend, la caisse retient la plus haute version commune (`SyncProtocol.negotiate`). Sans version commune : refus avec « mettez à jour l'application ». Actuellement : versions 2 à 2.
- **Messages** : un type inconnu devient `UnknownMessage` et est ignoré ; un champ inconnu est ignoré ; un champ absent prend sa valeur par défaut.
- **Données** : la version reçue est fusionnée sur la ligne existante. Un appareil plus ancien (colonne absente) ne l'efface pas ; un appareil plus récent (colonne ou table inconnue) est relayé tel quel par la caisse, qui conserve les champs qu'elle ne connaît pas pour les appareils qui les comprennent.
- Règle pour les évolutions : ajout de colonnes nullables ou de tables = compatible ; renommage, suppression ou changement de sens = nouvelle version de protocole.

## Conflits et anti-fraude

Sur la caisse serveur (autorité) :

- Entités modifiables : **dernier écrit gagne** sur `updatedAt` ; une version plus ancienne est écartée et l'émetteur reçoit la version qui fait foi.
- **Ticket clos** (`paid`, `cancelled`) : plus aucune modification ni ajout de ligne.
- **Ligne partie en cuisine** (`sentToKitchenAt` renseigné) : seul `kitchenStatus` peut encore changer (quantité, prix, suppression refusés).
- **Encaissement** : un ticket ne passe à `paid` que si les paiements reçus couvrent son total.
- `payments`, `stock_movements` : ajout seul, jamais modifiés ; pas de paiement sur un ticket annulé.
- Une modification refusée est accusée (pour ne pas boucler), signalée dans `ack.rejected` et corrigée chez l'émetteur : la caisse renvoie sa version, ou, pour une création refusée, la ligne marquée supprimée.

Sur un appareil connecté (réplique) : la version de la caisse fait foi, sauf si une modification locale de la même entité attend encore son `ack` (elle passera par l'arbitrage de la caisse).

## Écran cuisine

L'écran cuisine lit les lignes reçues (`sentToKitchenAt` renseigné, non servies, ticket non annulé) et les regroupe par ticket. Il n'écrit que `kitchenStatus` (+ `updatedAt`), seule modification acceptée par la caisse serveur sur une ligne partie en cuisine. Les plats d'un ticket déjà encaissé restent affichés jusqu'au service.

## Limites connues (V1)

- Le dernier-écrit-gagne dépend des horloges des appareils (à surveiller ; voir feuille de route).
- Numéros de ticket : chaque appareil doit avoir son préfixe (`pos_ticket_prefix`, `C1` par défaut), réglé dans Paramètres > Cet appareil (responsables). Un préfixe déjà vu sur les tickets d'un autre appareil est refusé.
- La carte doit être saisie sur la caisse serveur : elle est ensuite diffusée aux autres appareils.
- Le web ne peut pas héberger ni joindre le serveur local (pas de sockets) : il reste hors ligne.
- Windows demande d'autoriser l'application dans le pare-feu au premier démarrage du serveur.

## Feuille de route

1. Mesure de la dérive d'horloge (heure envoyée dans `hello`) pour fiabiliser le LWW.
2. TLS sur le réseau local.
3. Synchro de la caisse principale vers PostgreSQL cloud.
