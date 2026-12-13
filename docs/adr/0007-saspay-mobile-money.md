# ADR 0007 - Encaissement Mobile Money par SasPay

Statut : accepté

## Contexte
Le restaurant utilise l'agrégateur SasPay (https://docs.saspay.me) pour Orange Money (`orange_cm`) et MTN MoMo (`mtn_cm`) au Cameroun. La caisse fonctionne sans Internet une partie du temps et n'a pas de serveur public.

## Décision
- `SasPayMobileMoneyGateway` implémente `MobileMoneyGateway` (ADR 0005) :
  - demande au client : `POST /payments/softpay/`, `Idempotency-Key` = identifiant Gestia de la transaction, montant en XAF, `fee_charge_mode` choisi dans les réglages ;
  - suivi : `GET /payments/{id}/verify/` (`PENDING`, `SUCCESS`, `FAILED`, `CANCELLED`) ;
  - référence saisie hors ligne : recherchée dans `GET /transactions/?search=` ; trouvée et réussie du bon montant, elle est confirmée ; montant différent ou paiement échoué, elle est rejetée ; introuvable (paiement USSD fait hors SasPay, sur le compte marchand du restaurant), elle reste « à vérifier » plutôt que d'être rejetée à tort.
- Pas de webhook : il exige une URL publique joignable, ce qu'une caisse hors ligne n'a pas. Le rapprochement par interrogation (`reconcile`) le remplace.
- Erreurs : coupure, délai, 409, 429 et 5xx donnent `MobileMoneyUnavailable` (on réessaie) ; les autres refus donnent `MobileMoneyRequestRefused`, qui passe la transaction en échec et libère le ticket.
- Clé secrète : saisie dans Réseau local › Paiements Mobile Money, rangée dans le coffre du système via `flutter_secure_storage`, jamais en base ni synchronisée ni dans le code. Une clé de portée PAYIN est recommandée : volée, elle ne permet pas de sortir de l'argent (les payouts exigent en plus une IP autorisée).
- Sans clé, l'appareil reste sur `SandboxMobileMoneyGateway` et la fenêtre d'encaissement l'annonce (« mode démonstration »).

## Conséquences
- Chaque appareil qui encaisse en Mobile Money doit recevoir la clé.
- SasPay recommande de garder la clé côté serveur. Gestia n'ayant pas de serveur, la clé vit sur la caisse ; le risque est réduit par la portée PAYIN, le coffre du système et la possibilité de révoquer la clé depuis le tableau de bord.
- Linux nécessite `libsecret` (ajouté à la CI).

## Complément : mode manuel
Chaque appareil choisit son mode d'encaissement (Réseau local › Paiements Mobile Money) : démonstration, manuel ou SasPay.
- **Manuel** (`ManualMobileMoneyGateway`) : aucune demande au client, aucune vérification automatique. Le client paie par USSD sur le numéro marchand, la caisse saisit la référence du SMS, le ticket est encaissé « à vérifier ».
- Le gérant contrôle ensuite chaque référence sur les SMS du téléphone marchand (« Reçu » / « Pas reçu », `verifyByHand`). Chaque décision est inscrite au journal d'audit (`mobileMoneyVerified`). « Pas reçu » passe la transaction en refusée et la laisse signalée.
- Ce contrôle à la main est aussi proposé en mode SasPay pour les références que SasPay ne connaît pas.
