<!-- packages/features/dictionary/README.fr.md -->

# @ergopti/dictionary

<!-- translates: 60abe9418003 -->

Des listes de mots en sept langues, pour vérifier, compléter et prédire des mots hors ligne.

## Rôle

<!-- translates: 96bc82cda0bc -->

Le dictionnaire est la troisième couche de texte de l’application : il passe après les hotstrings écrits à la
main et avant les prédictions de l’IA. Il corrige un mot terminé d’après les mots qui le précèdent, propose la fin du
mot en cours et apprend les mots de l’utilisateur. Il ne change jamais un mot qui existe dans une langue
que l’utilisateur tape. La correction est activée par défaut, dans les langues de l’ordinateur. La page de conception
(`{ergoptia.docs}/design/dictionary-autocorrect.md`) donne les règles, l’origine des mots et les mesures.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `dictionary/`
de la partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent. Les lignes de menu restent
dans l’application, avec le menu.

## API publique

<!-- translates: c7c8ba8ea1a7 -->

Les ordinateurs utilisent le moteur des téléphones, qui se trouve dans `src/common/engine/words/` et répond comme
Android. Le module `src/common/engine/word_owner.lua` télécharge et charge les mots des langues écrites. Le moteur ne
répond rien tant qu’ils ne sont pas tous là. macOS et Linux l’exécutent dans leur propre Lua. Windows
l’exécute dans un petit programme à part et l’interroge par un canal nommé (`src/windows/engine/words_host.ahk`).
Le point d’entrée public, `src/common/engine/init.lua`, donne les langues qui ont des mots et les applications exclues.
La couche de chaque pilote se trouve aussi dans `src/<os>/engine/`. Elle décide quand interroger le moteur : après les
hotstrings, et jamais dans les applications où l’utilisateur ne veut aucune correction.

`src/android/engine/` est le moteur d’Android, en Java 8, sans aucun appel à Android. La classe `WordEngine` prédit le mot
suivant, complète et corrige d’après les mots qui précèdent le curseur. La classe `UserWords` garde ce que la frappe de
l’utilisateur lui apprend, sur l’appareil seulement. L’appelant ne lui donne jamais un champ de mot de passe, et
l’interroge depuis son propre fil d’exécution, jamais depuis celui qui dessine les touches.

npm reçoit `src/node/index.js` et les listes de mots, sans les moteurs :

- `listLanguages()` : chaque langue avec son `code`, son `title`, son nombre de mots (`words`), sa licence
  (`license`) et les auteurs à citer (`credit` et `contextCredit`).
- `openDictionary(code)` : `has(word)`, `frequency(word)`, `accents(word)`, `complete(start, limit)` et
  `next(before, limit)`. La liste anglaise n’a aucun mot d’une seule lettre.

## Données

<!-- translates: d8dd67b4ec44 -->

- `catalog/common/constants.toml` : les seuils de la construction, la force des corrections sur les ordinateurs et la
  façon de les compter.
- `catalog/common/limits.json` : le score de tous les mots d’une langue dans le moteur de mots des téléphones ; un
  générateur l’écrit pour Java et Swift.
- `catalog/common/charset.txt` : les lettres, leurs majuscules et leur forme sans accent.
- `catalog/common/excluded_apps.json` : les applications où la couche se tait.
- `catalog/common/dictionaries/` : les listes de mots, avec leurs sources et leurs licences. Aucun ordinateur ne les
  reçoit : elles servent à construire les fichiers de mots d’une version. La commande
  `node tools/build/generators/build-dictionaries.cjs` écrit `fr.txt` et `en.txt`, qui ne se modifient jamais à la main.
- `catalog/languages/context.toml` : la façon de classer les mots selon leur contexte, et les forces proposées à
  l’utilisateur. `context_sources.json` fixe les phrases utilisées et donne leur licence.
- `catalog/languages/<langue>/context.txt` : les mots qui en suivent un ou deux autres. La commande
  `node tools/build/generators/build-word-context.cjs --inputs <dossier>` écrit ce fichier, qui ne se modifie jamais à la main.
  À côté, `never_suggested.txt` liste les gros mots, qu’une application peut masquer.

Ces fichiers ne sont pas montés dans les applications d’ordinateur.

## Tests

<!-- translates: 90065433f0b6 -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:dictionaries
```

Il reconstruit les listes et refuse le moindre octet différent. La commande
`npm run test:word-context` demande un JDK. Elle compile le moteur Java et rejoue
`tests/android/unit/context.cases.json`. Elle mesure aussi la qualité sur des phrases jamais apprises, et refuse de
descendre sous les seuils de `context_quality.json`. `tests/common/unit/` contient les vecteurs que
tous les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore dans son dossier `tests/` et
s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: 51a6672095a6 -->

- Une langue : ajouter sa source et sa licence à `catalog/common/dictionaries/sources.json`, apprendre à
  `tools/build/generators/build-dictionaries.cjs` à la lire, puis reconstruire.
- Une règle : modifier d’abord `src/android/engine/`, puis `src/common/engine/words/` et `src/ios/engine/`, avec ses cas
  dans `tests/android/unit/context.cases.json`.
