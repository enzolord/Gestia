# ADR 0003 - Réseau local : mDNS + WebSocket

Statut : accepté, amendé (découverte par diffusion UDP au lieu de mDNS, voir ci-dessous)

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

## Amendement (implémentation)

La découverte utilise une **annonce UDP en diffusion** (port 47601, toutes les 2 s) plutôt que mDNS : aucun greffon natif n'est nécessaire (les greffons mDNS ne couvrent pas toutes nos plateformes, Linux et Windows notamment), et le comportement est identique sur Android, iOS, macOS, Windows et Linux. La saisie manuelle de l'adresse reste le secours si le routeur filtre la diffusion. Les appareils présentent un code réseau partagé et négocient la version du protocole (voir `docs/sync.md`).
