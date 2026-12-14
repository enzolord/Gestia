# ADR 0011 - Gestion de la carte : variantes, options, droits et audit

Statut : accepté

## Contexte
Seule une carte de démonstration pouvait être chargée : aucun écran pour créer ou modifier catégories, plats et prix. Les restaurants vendent aussi des formats (demi / entier, 33 cl / 65 cl) et des choix (accompagnement, suppléments, cuisson) qui changent le prix. Un changement de prix est une action sensible (fraude possible entre la carte et la caisse).

## Décision
- **Onglet « Carte »** dans Gestia Restaurant uniquement (pas dans Gestia Hôtel) : articles groupés par catégorie avec recherche et filtre des ruptures, fiche article plein écran, catégories ordonnées, groupes d'options, import.
- **Variantes** (`menu_item_variants`) : un article à variantes se vend toujours avec l'une d'elles ; son `priceXaf` vaut la variante la moins chère (prix « dès »). Un article dont toutes les variantes sont en rupture disparaît de la caisse.
- **Groupes d'options partagés** (`menu_option_groups`, `menu_options`) rattachés aux articles par `menu_item_option_groups` : un même groupe « Accompagnement » sert à plusieurs plats. Règle de choix `minSelect` / `maxSelect`, supplément `priceDeltaXaf` >= 0 par choix.
- **Caisse** : un appui sur un article à variantes ou à options ouvre une feuille de choix. `MenuSelectionPricer` (domaine, pur) vérifie les règles et calcule libellé et prix ; la caisse refait ce calcul côté données (`addItem`) au lieu de faire confiance à l'interface. La ligne copie le libellé complet (`Poulet DG (Entier) + Plantain`) et le prix final : l'historique, la cuisine, les factures et les rapports ne dépendent pas de la carte courante. Deux lignes brouillon ne se regroupent que si libellé et prix sont identiques.
- **Droits** : contenu et prix réservés au propriétaire et au gérant (`StaffPermissions.menu`) ; les ruptures (article, variante, option) aussi à la caisse et à la cuisine (`StaffPermissions.menuAvailability`), qui constatent le manque en service. Vérifié dans le dépôt (`StaffDirectory.require`), pas seulement à l'écran. En attendant la connexion par PIN, le signataire est choisi en haut de l'écran (même sélecteur que les avoirs).
- **Audit** : tout changement de prix (article, variante, supplément, y compris par import) → `menuPriceChanged` (ancien et nouveau prix, auteur) ; tout retrait d'article → `menuItemRemoved`. Créations et renommages ne sont pas audités (pas d'enjeu financier direct).
- **Rien n'est supprimé** : retrait logique (`deletedAt`) des catégories, articles, variantes, options et liens ; une catégorie non vide ne se retire qu'avec ses articles, sur confirmation.
- **Fiches techniques** : la fiche article affiche le coût matière (fiche technique × dernier prix d'achat), la marge brute, le ratio coût / prix (alerte au-delà de 40 %) et les ingrédients en stock insuffisant. La déduction de stock reste par article (variantes et options ne consomment pas d'ingrédients propres en V1).
- **Import** : texte collé depuis un tableur, `Catégorie ; Article ; Prix [; Cuisine oui/non] [; Description]`. Crée catégories et articles manquants, met à jour le prix d'un article existant (même nom, même catégorie, sans tenir compte des accents ni de la casse), signale chaque ligne refusée avec sa raison.
- **Synchronisation** : les quatre nouvelles tables sont synchronisées comme le reste de la carte. Les écritures (locales et reçues) écrivent toutes les colonnes, valeurs nulles comprises : une ligne restaurée (`deletedAt` remis à nul) ou une description vidée se propage. Auparavant, l'upsert de drift omettait les colonnes nulles d'une ligne de données.

## Conséquences
- Schéma v14, ajouts seulement.
- Consommation d'ingrédients par variante ou par option, horaires de disponibilité (carte du midi) et photos des plats : évolutions possibles, non couvertes en V1.
