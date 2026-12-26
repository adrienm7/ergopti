<!-- packages/layout/format/README.fr.md -->

# @ergopti/format

<!-- translates: 3a6cbc612720 -->

Le format source des dispositions Ergopti : sa spécification et le chargeur qui lit, valide et compile une
source. Un seul fichier TOML décrit les couches, les touches mortes, les tap-holds et les raccourcis d’une
disposition. Installé depuis npm, le paquet convertit aussi un fichier `.keylayout` de macOS en source, et une
source en `.keylayout`.

## Rôle

<!-- translates: bfc39adbb757 -->

Une source de disposition Ergopti est un document TOML qui décrit une disposition de clavier, avec ses
tap-holds, ses hotstrings et ses touches magique et de répétition. Ce paquet en fournit la spécification,
ainsi que le chargeur qui fait du modèle conçu pour le navigateur une API unique, à l’usage des outils et
des tests. Les dispositions elles-mêmes se trouvent dans `@ergopti/layouts`.

Le modèle que le chargeur exécute (`composer_model.js`, `source_model.js`, `source_compiler.js`,
`source_emulation.js`, `target_compiler.js`, `target_export.js`) appartient au paquet de l’éditeur,
`@ergopti/editor` (`packages/layout/editor/src/common/layout_composer/`, sauf `target_export.js`, qui est
dans `src/web/layout_composer/`). Les pages et les bundles de l’application le chargent encore depuis
`_shared/ui/layout_composer/`, un montage de ces dossiers dans l’application (plan de restructuration,
section 9.12).

## API publique

<!-- translates: 1d2c34c65ded -->

Le point d’entrée public est `src/common/index.js`. Il exporte :

- `MODEL_SCRIPTS` : les noms des scripts du modèle, dans l’ordre où une page les charge ;
- `TABLE_NAMES` : les tables de touches que lit le compilateur ;
- `createLayoutSource({ scripts, codec, tables })` : exécute les scripts et le codec TOML dans un même
  contexte vm et renvoie l’API des sources (`read`, `write`, `validate`, `compileKeylayout`,
  `compileEmulation`, `target` et les autres).

npm reçoit `src/node/index.js`, qui l’appelle avec des copies du modèle, du codec et des tables.

Ce point d’entrée ne lit aucun fichier et ne connaît aucun chemin du dépôt. Dans ce dépôt, c’est
`tools/lib/layouts/layout-source.cjs` qui charge les scripts, le codec et les tables, puis l’appelle.

## Données

<!-- translates: 55addfb32cf9 -->

`schema/layout-source-format.md` est la spécification du format : le schéma du document, les touches, les
couches, les touches mortes, les tap-holds et les limites de chaque cible.

## Tests

<!-- translates: 1e37ea58c0cf -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/format
```

`tests/common/unit/` exécute le chargeur sur de petits scripts écrits pour l’occasion et n’a donc besoin de
rien d’autre dans le dépôt. Le format lui-même est vérifié par les contrôles du dépôt sur les dispositions,
comme `node tools/test/test-layout-source.cjs`.

## Comment ajouter…

<!-- translates: d842f7238c2c -->

- Pour modifier le format : mettre à jour `schema/layout-source-format.md` en même temps que le modèle du
  navigateur, dans `packages/layout/editor/src/common/layout_composer/source_model.js`, puis lancer
  `node tools/test/test-layout-source.cjs`.
- Pour exposer une nouvelle fonction du compilateur : l’ajouter à l’objet que renvoie `createLayoutSource`
  dans `src/common/index.js`.
