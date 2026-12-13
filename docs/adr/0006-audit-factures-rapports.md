# ADR 0006 - Journal d'audit chaîné, factures conformes et rapports

Statut : accepté

## Contexte
La loi de finances 2026 (section 23) impose au Cameroun la facturation électronique en temps réel avec des logiciels autorisés par la DGI ; l'arrêté d'application (format, API, agrément) n'est pas publié. Les exigences attendues : numérotation continue sans trou, ventes inaltérables, mentions légales (raison sociale, NIU, HT / TVA 19,25 % / TTC, mode de paiement), transmission avec file hors ligne. Côté anti-fraude, le propriétaire absent doit voir les annulations et remises, et toute tentative d'effacer une trace doit se voir.

## Décision
- **Journal d'audit** (`audit_entries`) : ajout seul, une chaîne SHA-256 par appareil (`sequence` continue, `previousHash`, `hash` sur une forme JSON canonique). Écrit dans la transaction de l'action (annulation, remise fidélité, émission de facture, changement d'identité fiscale). Des déclencheurs SQLite refusent `UPDATE` et `DELETE`. `AuditChainVerifier` détecte une entrée modifiée, supprimée ou insérée. Synchronisé sur le réseau local ; le serveur n'écrase jamais une entrée existante.
- **Factures** (`invoices`) : émises à la demande pour un ticket payé, une par ticket. Série par appareil (`F` + préfixe des tickets, ex. `FC1-000042`), séquence continue sans remise à zéro. Le contenu imprimé complet (vendeur, client, lignes, paiements, ventilation TVA) est figé en JSON canonique et scellé par `contentHash`, chaîné à la facture précédente de la série. Mêmes déclencheurs d'inaltérabilité. Correction future uniquement par avoir.
- **TVA** : prix TTC ; HT = arrondi(TTC / 1,1925), TVA = TTC - HT (aucun écart d'arrondi). Régime paramétrable (`business_profiles.tax_regime`) : forfaitaire sans TVA, simplifié ou réel.
- **DGI** : interface `EInvoicingGateway`. Par défaut `PendingRegulationGateway` (les factures restent en file `e_invoice_submissions`, propre à l'appareil émetteur). L'implémentation agréée se branchera sans changer le reste.
- **Rendus** : PDF A4 (paquet `pdf`, police Inter embarquée) et ticket texte 32/48 colonnes encodé en ESC/POS (ASCII). Le transport vers l'imprimante est à part.
- **Rapports** : calculés localement (`SalesReportBuilder`, fonction pure) par jour, article, moyen de paiement, employé, avec annulations et motifs.
- **Suivi à distance** : `RemoteMonitoringService` publie un `OwnerSnapshot` (rapport du jour, état du journal et des factures) via `CloudReportGateway` quand `InternetProbe` le permet. En V1, cloud simulé en mémoire, sans clé : l'hébergement réel (au Cameroun ou autorisé par l'APDP) se branchera derrière l'interface.

## Conséquences
- Schéma v7, ajouts seulement ; la migration crée les tables, index et déclencheurs.
- Un appareil qui perd sa base perd sa chaîne : la sauvegarde avant migration et la synchronisation avec la caisse serveur en gardent une copie.
- Deux appareils hors ligne pourraient facturer le même ticket : chaque facture reste valide et numérotée ; le cas est visible dans la liste.

## Alternatives écartées
- Numérotation globale au restaurant : impossible hors ligne sans serveur joignable.
- Signature asymétrique par appareil dès la V1 : dépend du cahier technique DGI (FIS-06, V2).
