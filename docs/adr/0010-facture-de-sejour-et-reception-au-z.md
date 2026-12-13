# ADR 0010 - Facture de séjour et encaissements de la réception dans le Z

Statut : accepté

## Contexte
Au départ du client, la note du séjour (hébergement + tickets mis sur la chambre − paiements de la réception) ne produisait qu'un document imprimable, sans valeur fiscale. Les paiements de la réception (`reservation_payments` : acomptes et solde) n'apparaissaient dans aucune clôture Z, alors qu'ils entrent dans la même caisse.

## Décision
- **Facture de séjour dans la table `invoices`** (v13), et non dans une table à part : même série d'appareil (`FC1`), même numérotation continue, même scellement chaîné, même file DGI, même vérification (`verifyInvoices`). `order_id` devient facultatif et `reservation_id` apparaît ; une contrainte `CHECK` impose exactement l'un des deux, l'index unique `idx_invoices_reservation` une seule facture par séjour. La table est reconstruite par drift (`alterTable`), qui recrée ses index et ses déclencheurs d'inaltérabilité.
- **Émission après le départ** (`DriftInvoiceRepository.issueForStay`), depuis la note : hébergement (nuits × tarif figé) puis le détail des articles de chaque ticket mis sur la chambre ; paiements de la réception regroupés par moyen, avec le rendu éventuel. Le contenu porte la clé `stay` (réservation, chambre, dates), absente des factures de ticket dont le contenu scellé reste identique.
- **Pas de double facturation** : un ticket mis sur la chambre n'apparaît plus dans les tickets à facturer et sa facture séparée est refusée ; il est facturé avec le séjour. Un ticket déjà facturé à part avant la v13 n'est pas repris (ligne « Tickets facturés à part » dans les paiements).
- **Avoir** : pas encore possible sur une facture de séjour (`credit_notes.order_id` est obligatoire) ; refus explicite, bouton masqué.
- **Rapport Z** : les paiements de la réception non clôturés sont couverts par le Z (`z_report_items.entity_table = 'reservation_payments'`), présentés à part par moyen (« Réception (hôtel) ») et ajoutés aux espèces attendues. Ce sont des encaissements, pas des ventes : les ventes nettes et le grand total ne changent pas, car les tickets mis sur la chambre y sont déjà (moyen « Sur la chambre »). Un Z sans réception garde exactement le contenu d'avant.

## Conséquences
- Schéma v13 : reconstruction de `invoices` (données copiées à l'identique), nouvel index unique.
- L'hébergement n'entre pas dans les ventes du Z (il n'est pas une vente de caisse) ; son chiffre d'affaires est suivi par les indicateurs hôteliers et par les factures de séjour.
- L'avoir sur facture de séjour viendra avec une reconstruction de `credit_notes`.
