# ADR 0009 - Ménage et état des chambres (Gestia Hôtel, module 3)

Statut : accepté

## Contexte
La réception doit savoir quelles chambres peuvent être vendues, et les femmes de chambre quelles chambres faire, dans quel ordre, depuis leur téléphone. Les appareils travaillent hors ligne et se synchronisent sur le réseau local ; les départs sont saisis à la réception, le ménage sur les téléphones.

## Décision
- **Deux axes** : l'occupation (libre ou occupée) se déduit des réservations (`checkedIn`) ; l'état de ménage est enregistré : `ready` (prête), `dirty` (sale), `cleaning` (en nettoyage), `outOfService` (hors service). Une chambre vide et prête s'affiche « Libre ».
- **Table `room_statuses`** : une ligne par chambre, identifiant = celui de la chambre, dernier écrit gagne. Sans ligne, la chambre est prête.
- **Départ = chambre sale, sans écriture** : une réservation passée `checkedOut` après le dernier changement d'état rend la chambre sale (`effectiveRoomStatus`). L'état reste juste même si le départ est saisi sur un autre appareil hors ligne, et le module « arrivée et départ » n'a rien à appeler. Hors service l'emporte toujours.
- **Tâches (`housekeeping_tasks`)** : une par chambre et par jour de travail (minuit UTC), de nature départ, recouche ou grand ménage, statut à faire, en cours, terminée, annulée. « Préparer les tâches du jour » crée un départ pour chaque chambre sale ou qui se libère aujourd'hui et une recouche pour chaque chambre occupée, sans doublon. Commencer passe la chambre « en nettoyage », terminer la passe « prête » (remarque facultative : objet oublié, panne).
- **Ordre de travail** : tâches en cours, puis chambres attendues aujourd'hui, puis départs, recouches, et numéro de chambre.
- **Hors service** : motif obligatoire, réservé au propriétaire et au gérant, inscrit au journal d'audit chaîné (`roomOutOfService`). La remise en service (`roomBackInService`) repasse la chambre « sale » et ajoute un grand ménage.
- **Personnel** : nouveau rôle `housekeeper` (« Ménage ») ; en attendant la connexion par PIN, la femme de chambre choisit son nom en haut de « Mes tâches » et la réception peut ajouter une personne au ménage.
- **Synchro** : les deux tables sont échangées comme les autres. Correctif commun : les dates reçues sont relues en UTC (`UtcValueSerializer`), comme celles écrites sur place, pour que les comparaisons sur les dates stockées en texte (`day = ?`, plages de séjour) donnent le même résultat sur tous les appareils.

## Conséquences
- Schéma v10, ajouts seulement.
- L'onglet Ménage est dans le module Hôtel, entre Réservations et Chambres.
- À suivre : bloquer la réservation d'une chambre hors service sur ses dates, et s'appuyer sur `checked_out_at` quand le module « arrivée et départ » l'ajoutera.
