<!-- packages/features/actions/README.fr.md -->

# @ergopti/actions

<!-- translates: e56b4bc8db89 -->

Exécute les actions que lance un raccourci, un geste, une touche maintenue ou un hotstring : fenêtres, son et vidéo,
captures d’écran, texte, applications et commandes.

## Rôle

<!-- translates: 40f4bfa81df9 -->

Une action est une chose que l’application sait faire : déplacer une fenêtre, baisser le son, lire le texte d’une zone
de l’écran, ouvrir le chemin sélectionné, lancer une commande. L’utilisateur l’attribue à une touche, à un geste ou à
un hotstring. Ce paquet l’exécute, quel que soit ce qui l’a lancée.

- **Partie commune** : la liste des actions telle que les pilotes la lisent, la vérification de la valeur qu’une action
  demande, et les rubriques de la fenêtre qui les présente.
- **Partie de chaque pilote** : le code qui agit sur le système. Windows appelle ses propres fonctions. macOS passe par
  Hammerspoon et l’application Raccourcis d’Apple, et Linux par les commandes du bureau.

Le nom de chaque action et les systèmes qui la proposent sont des données, gardées dans un paquet à part. Les menus et
les fenêtres restent dans l’application.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans les dossiers `shortcuts/` et `gestures/` de la partie partagée et
de chaque pilote. Chacun de ces emplacements est un montage généré à partir de ce paquet (`mounts` dans
manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet près, les noms des
modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se font ici, jamais dans un
montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 500acbd94715 -->

Le point d’entrée public est `src/common/engine/actions/catalogue.lua`, la liste des actions que lisent les pilotes Lua. La
partie propre à chaque pilote est dans `src/<os>/engine/` et `src/<os>/adapters/`. Les copies Lua
qu’écrivent les générateurs sont dans `_generated/common/`.

## Données

<!-- translates: 1e6d62f02a41 -->

Le module n’a pas de données propres : `catalog/`, qui est un paquet à part, nomme les actions et les systèmes qui les
proposent.

## Tests

<!-- translates: c47222272684 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:action-catalogue-codegen
npm run test:user-action-vectors-shared
```

`tests/common/unit/` contient les cas que les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore
dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: a8337e08b5ad -->

- Ce que fait une action sur un système : modifier sa fonction dans `src/<os>/engine/`, puis son cas dans les tests de
  ce pilote.
- La vérification d’une valeur saisie : modifier `src/common/engine/actions/parameter_validation.lua`, avec un cas dans
  `tests/common/unit/parameters/`.
