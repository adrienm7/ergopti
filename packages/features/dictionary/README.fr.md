<!-- packages/features/dictionary/README.fr.md -->

# @ergopti/dictionary

<!-- translates: 96f030354ab4 -->

Corrige un mot terminé qu’aucune des langues tapées ne connaît, et complète le mot en cours de frappe. Tout se
passe hors ligne, avec les listes de mots français et anglais que partagent tous les pilotes.

## Rôle

<!-- translates: c4e5799b9231 -->

Le dictionnaire est la troisième couche de texte de l’application : il passe après les hotstrings écrits à la
main et avant les prédictions de l’IA. Il remet un accent oublié, corrige une lettre mal tapée et propose le mot
le plus fréquent qui commence par les lettres déjà tapées. Il ne change jamais un mot qui existe dans une langue
que l’utilisateur tape, et il est désactivé par défaut sur Windows, macOS et Linux. La page de conception
(`{ergoptia.docs}/design/dictionary-autocorrect.md`) donne les règles, l’origine des mots et les mesures.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `dictionary/`
de la partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent. Les lignes de menu restent
dans l’application, avec le menu.

## API publique

<!-- translates: c9e98c920b69 -->

Le point d’entrée public est `src/common/engine/init.lua`, le moteur de macOS et de Linux. Il reçoit un mot et les
langues utilisées, et répond par une correction ou une complétion. Sa version AutoHotkey est
`src/windows/engine/dictionary.ahk`, tenue de donner les mêmes réponses aux mêmes vecteurs. La couche de chaque
pilote se trouve aussi dans `src/<os>/engine/`. Elle décide quand interroger le moteur : après les hotstrings, et jamais dans les
applications où l’utilisateur ne veut aucune correction.

## Données

<!-- translates: 08f4de72c7c2 -->

- `catalog/common/constants.toml` : tous les seuils et le coût de chaque correction, lus à la construction et par
  les trois pilotes.
- `catalog/common/charset.txt` : les lettres, leurs majuscules et leur forme sans accent.
- `catalog/common/excluded_apps.json` : les applications où la couche se tait.
- `catalog/common/dictionaries/` : les listes de mots, avec leurs sources et leurs licences. La
  commande `node tools/build/generators/build-dictionaries.cjs` écrit `fr.txt`, `en.txt` et
  `catalog/common/keyboard_neighbours.txt` ; ces trois fichiers ne se modifient jamais à la main.

## Tests

<!-- translates: 19646e2bf01a -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:dictionaries
```

Il reconstruit les listes et refuse le moindre octet différent. `tests/common/unit/` contient les vecteurs que
tous les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore dans son dossier `tests/` et
s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: d3956a8b2dfc -->

- Une langue : ajouter sa source et sa licence à `catalog/common/dictionaries/sources.json`, apprendre à
  `tools/build/generators/build-dictionaries.cjs` à la lire, puis reconstruire.
- Une règle : modifier ensemble `src/common/engine/` et `src/windows/engine/dictionary.ahk`, avec ses cas dans
  `tests/common/unit/dictionary_vectors.json`.
