# ADR 0005 - Paiements Mobile Money liés au ticket

Statut : accepté

## Contexte
Au Cameroun, une grande part des additions se règle par Orange Money ou MTN MoMo. Aujourd'hui, le client paie souvent sur le numéro personnel d'un employé : l'argent n'est rattaché à aucun ticket et échappe au contrôle. La caisse doit aussi continuer à encaisser quand Internet est coupé.

## Décision
- Chaque paiement Mobile Money est une ligne de `mobile_money_transactions`, toujours liée à un ticket. Le ticket ne passe « payé » qu'avec un `payments` du montant exact, écrit dans la même transaction (`OrderSettlement`, partagé avec l'encaissement espèces).
- Deux voies :
  1. **Demande au client** (Internet) : la caisse envoie une demande de paiement au numéro du client, qui valide avec son code secret. Le ticket est encaissé à la confirmation de l'opérateur, référence comprise.
  2. **Référence du SMS** (hors ligne) : le client paie par USSD sur le compte marchand du restaurant ; la caisse saisit la référence du SMS. Le ticket est encaissé, la transaction reste `toReconcile` jusqu'à vérification.
- Anti-fraude : une référence ne paie qu'un ticket ; tant qu'une demande attend le client, le ticket ne peut être ni modifié, ni annulé, ni encaissé autrement ; une référence refusée par l'opérateur (inconnue ou montant différent) passe `rejected` et reste signalée à la caisse.
- Les opérateurs sont derrière l'interface `MobileMoneyGateway`. En V1, l'application utilise `SandboxMobileMoneyGateway` (simulation, sans identifiants). Les connecteurs réels (MTN MoMo Collection « request to pay », API Orange Money) s'ajouteront comme implémentations de cette interface, sur la caisse serveur, avec des identifiants lus dans la configuration locale et jamais dans le code.
- Les appels réseau ne sont jamais faits dans une transaction SQLite.
- Le rapprochement (`reconcile`) vérifie les demandes en attente et les références saisies hors ligne dès que l'opérateur est joignable.

## Conséquences
- Tout paiement Mobile Money est traçable par ticket, par opérateur et par référence.
- Le restaurant encaisse même sans Internet ; le risque (fausse référence) est borné par la vérification a posteriori et l'alerte.
- Schéma v4 ; la table est synchronisée sur le réseau local comme les autres.

## Alternatives écartées
- Saisie libre d'une référence sans vérification : invérifiable, ne règle pas la fraude.
- Exiger Internet pour tout paiement Mobile Money : bloque la caisse lors des coupures fréquentes.
- Agrégateur de paiement tiers imposé : choix commercial laissé au restaurant ; l'interface le permet plus tard.
