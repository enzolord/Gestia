# Contribuer à Gestia

## Branches

`<type>/<sujet-court>`, par exemple `feat/encaissement-momo`, `fix/total-commande`, `docs/sync`, `chore/ci`. Types : `feat`, `fix`, `docs`, `refactor`, `test`, `chore`, `ci`. Partir de la branche principale, PR courtes.

## Commits

[Conventional Commits](https://www.conventionalcommits.org/fr/) : `type(portée): résumé à l'impératif`, ex. `feat(pos): calcul des remises`. La portée est le module (`pos`, `kitchen`, `inventory`, `customers`, `menu`, `staff`, `core`, `db`, `sync`).

## Avant d'ouvrir une PR

- [ ] `dart run build_runner build` à jour (les `*.g.dart` ne sont pas commités)
- [ ] `dart format .` sans modification
- [ ] `dart analyze` sans avertissement
- [ ] `flutter test` au vert, avec des tests pour le nouveau comportement
- [ ] Règles de dépendance respectées (voir `docs/architecture.md`)
- [ ] Argent en entiers XAF ; pas de `double`
- [ ] Documentation mise à jour si le comportement ou l'architecture change ; nouvelle décision structurante = nouvel ADR dans `docs/adr/`

## Changement de schéma

Toute modification de table doit, dans la même PR :

1. incrémenter `AppDatabase.latestSchemaVersion` ;
2. inclure l'instantané `drift_schemas/` généré par `dart run drift_dev make-migrations` ;
3. inclure la migration dans `_upgrade` et les tests de migration (`test/drift/`) ;
4. ne jamais modifier un instantané déjà publié.

Procédure détaillée : [docs/database.md](docs/database.md).
