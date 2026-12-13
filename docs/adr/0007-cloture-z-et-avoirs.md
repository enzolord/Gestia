# ADR 0007 - Clôture Z et avoirs

Statut : accepté

## Contexte
Une facture scellée (ADR 0006) ne se modifie pas : il faut un moyen légal de la corriger quand un client est remboursé. Le restaurateur doit aussi arrêter chaque journée par une clôture inaltérable (totaux par moyen de paiement, TVA, annulations, remises, comptage de caisse), et le propriétaire doit voir tout écart de caisse.

## Décision
- **Avoirs** (`credit_notes`) : seul moyen de corriger une facture. Série propre par appareil (`A` + préfixe des tickets, ex. `AC1-000001`), séquence continue, contenu figé en JSON canonique, chaîné à l'avoir précédent. Toujours lié à une facture ; quantités reprises plafonnées aux quantités facturées (avoirs précédents déduits) et montant plafonné à ce qui a été payé en argent (hors points de fidélité). Remboursement en espèces, Orange Money ou MTN MoMo (le transfert Mobile Money se fait depuis le compte marchand, l'avoir en garde la trace). Retour en stock au choix (mouvements `returned`, fiches techniques). Reprise des points gagnés sur le montant remboursé (écriture `reversal`, jamais plus que ce que le ticket a rapporté). Inscrit au journal d'audit (`refund`). Réservé au propriétaire et au gérant.
- **Rapport Z** (`z_reports`) : série par appareil (`ZC1-000001`), séquence continue, contenu figé et chaîné, grand total perpétuel. Couvre les tickets clos (payés ou annulés) et les avoirs pas encore couverts, quel que soit l'appareil d'origine : un ticket synchronisé en retard tombe dans la clôture suivante. Contient ventes TTC, remises fidélité, encaissements et remboursements par moyen, ventilation HT / TVA des ventes nettes, annulations, fond de caisse, espèces attendues et comptées, écart. Inscrit au journal d'audit (`zReportClosed`). Réservé au propriétaire, au gérant et au caissier. Le rapport X (aperçu non enregistré) montre la période en cours.
- **Verrouillage** : `z_report_items` lie chaque Z à ses pièces. Des déclencheurs SQLite refusent toute modification ou suppression d'un ticket clôturé, de ses paiements et de ses lignes (seul l'avancement en cuisine reste possible), ainsi que de `credit_notes`, `z_reports` et `z_report_items`.
- **Rendus** : `PrintableDocument`, rendu en ticket thermique 32/48 colonnes (`ThermalLayout`) ou en PDF A4 (`PrintablePdf`).
- **Droits** : en attendant la connexion par code PIN (module Personnel), l'auteur est choisi parmi les comptes actifs autorisés ; s'il n'y a aucun responsable, l'écran propose de créer le compte du propriétaire.

## Conséquences
- Schéma v8, ajouts seulement : la migration crée les tables, index et déclencheurs.
- `z_report_items` reste sur l'appareil qui clôture : la clôture se fait sur la caisse principale. Les Z eux-mêmes sont synchronisés (inaltérables partout).
- Les avoirs ne sont pas encore mis en file de transmission DGI : à brancher avec l'intégration agréée.
