# ADR 0009 - Liaison Booking.com et Expedia par calendriers iCal

Statut : accepté

## Contexte
Les hôtels vendent leurs chambres sur Booking.com et Expedia en plus des réservations directes. Sans liaison, une chambre vendue en ligne peut être revendue à la réception (surréservation). Les API de connectivité de Booking.com et d'Expedia sont réservées aux éditeurs agréés (partenariat, certification) et supposent un serveur toujours joignable, alors que Gestia fonctionne d'abord hors ligne.

## Décision
- **Calendriers iCal par chambre**, mécanisme que les deux canaux proposent sans agrément : Gestia lit le lien d'export du canal (ses réservations) et publie son propre calendrier des nuits prises, que le canal lit.
- **Import** (`ChannelSyncPlanner`) : un événement nouveau crée une réservation `confirmed` au canal concerné, au tarif du type de chambre ; un changement de dates déplace une réservation pas encore arrivée ; un événement disparu annule une réservation pas encore arrivée (motif « Annulée sur … » au journal d'audit). Les séjours passés ne sont jamais touchés. `channel_bookings` relie l'`UID` du canal à la réservation, sans doublon.
- **Conflit** (nuit déjà prise dans Gestia) : rien n'est écrasé ; le lien affiche « Conflit » et la réception tranche.
- **File tolérante aux coupures** (`ChannelSyncService`) : chaque lien est synchronisé quand il est dû (toutes les 30 minutes) ; un échec (pas d'Internet, délai, lien invalide) est noté et retenté après 2, 4, 8… minutes, au plus 2 heures. La caisse n'est jamais bloquée.
- **Un seul appareil importe** : la caisse principale (ou un appareil seul). Les tablettes clientes reçoivent les réservations importées par le réseau local, ce qui évite les doublons.
- **Export** : le calendrier exclut les réservations venues du même canal. Sa mise en ligne passe par `CalendarPublisher` ; tant que l'hébergement cloud n'est pas choisi (APDP, comme le suivi à distance), le calendrier peut être copié, et l'adresse publique viendra avec l'hébergement.

## Conséquences
- Délai de 30 minutes au plus entre une vente en ligne et le planning : risque résiduel de surréservation sur ce délai, accepté par la plupart des petits hôtels qui utilisent déjà l'iCal.
- iCal ne transmet ni le nom du client ni le prix : les réservations importées s'appellent « Client Booking.com » et prennent le tarif du type de chambre, à corriger à l'arrivée.
- Une connexion directe aux API (tarifs, disponibilités en temps réel) reste possible plus tard derrière la même interface, si Gestia devient partenaire agréé.
