# ADR 0001 - Flutter multiplateforme

Statut : accepté

## Contexte
Les restaurants utilisent des PC (Windows/Linux/macOS) en caisse et des téléphones/tablettes Android pour les serveurs et la cuisine. Petite équipe, un seul code souhaité.

## Décision
Application unique en Flutter/Dart ciblant Android, Windows, Linux, macOS et web.

## Conséquences
- Un code partagé pour toutes les plateformes ; mêmes tests.
- Le web impose des variantes (connexion SQLite via wasm ; pas de serveur local sur le web).
- Dépendance à l'écosystème Flutter et à ses mises à jour.

## Alternatives écartées
- Applications natives par plateforme : coût de maintenance trop élevé.
- Application web seule : dépend d'internet et limite l'accès au matériel et au réseau local.
- Electron + app mobile séparée : deux bases de code.
