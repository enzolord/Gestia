# ADR 0004 - Identifiants UUID v7 générés sur l'appareil

Statut : accepté

## Contexte
Plusieurs appareils créent des commandes en parallèle, hors ligne. Les identifiants auto-incrémentés entreraient en collision.

## Décision
Toute entité synchronisée a un `id` texte UUID v7 généré sur l'appareil (`IdGenerator`, `UuidV7Generator`). Le numéro de ticket lisible est préfixé par l'appareil. `sync_outbox` garde un `seq` local auto-incrémenté (non synchronisé).

## Conséquences
- Pas de coordination ni de conflit d'identifiants.
- UUID v7 triés dans le temps : index SQLite plus compacts que l'UUID v4.
- Identifiants plus longs que des entiers (36 caractères).
- Générateur injectable pour des tests déterministes.

## Alternatives écartées
- Entiers auto-incrémentés : collisions hors ligne.
- UUID v4 : fragmentation des index.
- Plages d'identifiants par appareil : gestion fragile.
