# ADR 0008 - Gestia Hôtel dans le même dépôt

Statut : accepté

## Contexte
Des hôtels et hôtels-restaurants du Cameroun ont les mêmes besoins de fond que les restaurants (caisse hors ligne, Mobile Money, stocks, fichier clients, factures conformes, audit, clôture Z), plus des besoins propres : planning des chambres, réservations avec acompte, arrivée et départ, note unique qui regroupe chambre, restaurant et bar, ménage. Le restaurant d'un hôtel et sa réception partagent clients, paiements et rapports.

## Décision
- **Un module `hotel` dans l'application Gestia**, et non un produit séparé : il réutilise tel quel le socle (base locale, réseau local, synchronisation, fichier clients, paiements, audit, factures).
- **Ordre de livraison** : 1) chambres, tarifs, planning et réservations ; 2) arrivée, départ et note unique (consommations de la caisse « mises sur la chambre », facture conforme au départ) ; 3) ménage et état des chambres ; puis rapports hôteliers (occupation, prix moyen) et liaison avec les sites de réservation.
- **Dates de séjour** : jours calendaires à minuit UTC, arrivée incluse et départ exclu (`StayPeriod`). Une nuit est un jour du séjour ; un départ et une arrivée le même jour ne se chevauchent pas.
- **Surréservation** : refusée à la saisie (requête sur la chambre et les nuits, réservations `confirmed` et `checkedIn`). Deux appareils hors ligne peuvent réserver la même nuit : la caisse serveur garde la première reçue et renvoie la réservation refusée marquée supprimée (règle `reservations` de `SyncApplier`).
- **Client** : la réservation garde le nom et le téléphone saisis et se rattache à la fiche du CRM par le téléphone (créée au besoin). Le tarif par nuit est figé sur la réservation.
- **Acomptes** (`reservation_payments`) : ajout seul (déclencheurs SQLite), référence obligatoire pour Mobile Money. Ils seront repris dans la note du séjour au module 2.
- **Annulation** : motif obligatoire, inscrite au journal d'audit (`reservationCancelled`) avec les acomptes reçus.

- **Arrivée** (v10) : possible à partir de la date d'arrivée ; fiche de police obligatoire (nom, nationalité, pièce d'identité), une par réservation avec l'identifiant de la réservation pour éviter les doublons entre appareils. Pendant le séjour, seuls le départ (prolongation ou départ anticipé), le tarif, les personnes et les remarques changent.
- **Note unique** : la caisse propose « Sur la chambre » pour un client en séjour. Le ticket est encaissé normalement (stock, fidélité, rapport Z) avec la méthode de paiement `roomCharge` et la référence de la réservation, et rattaché au séjour par `room_charges` (ajout seul, un ticket sur une seule chambre). La note = hébergement + ces tickets − paiements de la réception.
- **Départ** : refusé tant que la note n'est pas soldée ; la note s'imprime en ticket thermique ou en PDF.

## Conséquences
- Schémas v9 et v10, ajouts seulement.
- Dans le rapport Z de la caisse, « Sur la chambre » apparaît comme un moyen de paiement à part (pas d'espèces attendues). Les encaissements de la réception (`reservation_payments`) et la facture conforme de l'hébergement relèvent des rapports hôteliers, module suivant.
- L'onglet Hôtel est visible sur tous les appareils ; un réglage pour le masquer dans les restaurants sans hébergement viendra avec le paramétrage de l'établissement.
- Les acomptes Mobile Money sont saisis avec leur référence ; la demande de paiement SasPay rattachée à une réservation viendra avec la note unique.
