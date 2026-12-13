# ADR 0002 - SQLite local avec drift (offline-first)

Statut : accepté

## Contexte
La connexion internet est instable au Cameroun ; la caisse ne doit jamais s'arrêter.

## Décision
Chaque appareil possède une base SQLite locale, accédée via drift. Les écritures sont locales d'abord, avec un journal de synchronisation (outbox transactionnel). Les migrations sont versionnées (instantanés dans `drift_schemas/`), précédées d'une sauvegarde automatique ; le retour arrière consiste à restaurer cette sauvegarde. Dates en texte ISO-8601, montants en XAF entiers.

## Conséquences
- Fonctionnement complet hors ligne, lectures rapides.
- Il faut gérer la synchro et les conflits (voir `docs/sync.md`).
- Chaque changement de schéma exige migration, instantané et tests.

## Alternatives écartées
- Base cloud seule : inutilisable hors ligne.
- Hive / Isar : moins adaptés aux données relationnelles et aux migrations contrôlées.
- Scripts de migration `down` : peu fiables en SQLite, remplacés par la restauration d'une sauvegarde.
