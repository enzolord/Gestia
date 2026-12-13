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

## Conséquences
- Schéma v9, ajouts seulement.
- L'onglet Hôtel est visible sur tous les appareils ; un réglage pour le masquer dans les restaurants sans hébergement viendra avec le paramétrage de l'établissement.
- Les acomptes Mobile Money sont saisis avec leur référence ; la demande de paiement SasPay rattachée à une réservation viendra avec la note unique.
