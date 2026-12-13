# ADR 0003 - Réseau local : mDNS + WebSocket

Statut : accepté (implémentation à venir)

## Contexte
Caisses, cuisine et mobiles d'un même restaurant doivent échanger en temps réel sans internet ni configuration d'adresses IP.

## Décision
Le PC de la caisse principale héberge un serveur WebSocket et l'annonce par mDNS (`_gestia._tcp`). Les autres appareils le découvrent et s'y connectent. Messages JSON versionnés (`hello`, `changes`, `ack`). Le métier ne dépend que des interfaces de `core/sync`.

## Conséquences
- Aucune saisie d'IP ; fonctionne sans internet.
- La caisse principale est un point central : sa panne coupe la synchro locale, pas la vente (chaque appareil garde sa base).
- mDNS peut être bloqué par certains routeurs ; prévoir une saisie manuelle de secours.
- Le web ne peut pas héberger de serveur.

## Alternatives écartées
- Serveur cloud obligatoire : inutilisable hors ligne.
- Bluetooth / Wi-Fi Direct : portée et compatibilité inégales entre plateformes.
- Pair-à-pair complet : complexité de coordination supérieure.
