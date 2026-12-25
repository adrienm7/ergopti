<!-- packages/features/workflows/README.fr.md -->

# @ergopti/workflows

<!-- translates: 598f138a6e4e -->

Exécute les suites d’étapes que l’utilisateur compose : touches, textes, clics, attentes, lectures de l’écran et
commandes.

## Rôle

<!-- translates: ea8f9341da80 -->

Un workflow est une liste d’étapes qui porte un nom. Il se lance comme toute autre action : par un raccourci, un geste,
une touche maintenue ou un hotstring. Une étape peut dépendre d’une condition, se répéter, ou garder une valeur pour
une étape suivante. Ce paquet vérifie un workflow, l’exécute étape par étape et l’arrête quand une étape dure trop
longtemps. Il demande aussi l’accord de l’utilisateur avant qu’un workflow importé lance une commande.

Les trois systèmes partagent un seul modèle et un seul interpréteur. macOS et Linux exécutent le code Lua, et Windows
son portage AutoHotkey ; les mêmes cas vérifient les deux. La fenêtre d’édition reste dans l’application.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `shortcuts/` de la
partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 2f2771387493 -->

Le point d’entrée public est `src/common/engine/model.lua`, qui vérifie un fichier de workflows. Le fichier
`interpreter.lua` traduit les étapes en effets, et `runner.lua` leur donne une durée maximale. Le portage AutoHotkey
est dans `src/windows/engine/`. Le fichier `workflows.lua` de `src/macos/engine/` et de `src/linux/engine/` réalise les effets.

## Données

<!-- translates: 78287364b2cc -->

`catalog/common/steps.json` liste les types d’étape, leurs champs et leurs limites. Le README du même dossier décrit
le fichier que l’utilisateur peut exporter.

## Tests

<!-- translates: 58ff47b85f74 -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:workflow-model-vectors
```

`tests/common/unit/` contient les cas que les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore
dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: 4ee37423215d -->

- Un type d’étape : le déclarer dans `catalog/common/steps.json`, puis lui donner son effet dans
  `src/common/engine/interpreter.lua` et dans le portage AutoHotkey. Ajouter enfin un cas à
  `tests/common/unit/interpreter_vectors.json`.
