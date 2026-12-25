<!-- packages/layout/editor/README.fr.md -->

# @ergopti/editor

<!-- translates: 8234efa81f95 -->

Modifie une source de disposition Ergopti et la compile pour chaque cible (keylayout de macOS, KLC et
DLL de Windows, XKB de Linux). Le paquet contient le modèle, l’outil qui compose une disposition couche
par couche et l’éditeur de couches que le Lab assemble. Installé depuis npm, il modifie une disposition par le
code, vérifie chaque changement et l’exporte pour macOS et Windows, sans page ni compilateur.

## Rôle

<!-- translates: beb104f1d717 -->

L’éditeur de dispositions du Lab (`@ergopti/lab`) et le gestionnaire de dispositions de l’application
modifient une même source de disposition et l’exportent vers chaque système. Ce paquet réunit le code qui
sert à modifier et à compiler, identique sur Windows, macOS, Linux et le site. On y trouve le modèle de
l’éditeur, le compilateur de sources et la table d’émulation, les compilateurs de chaque cible et le modèle
de l’éditeur de couches. La conception est décrite dans
[packages/layout/editor/docs/layout-composer.md](docs/layout-composer.md).

L’application et le site lisent encore ces fichiers dans les dossiers `layout_editor/`, `layout_composer/`
et `layer_editor/` de l’arborescence d’interface partagée de l’application. Chacun de ces dossiers est un
montage généré à partir de `src/common/<folder>/`, `src/web/<folder>/` et `_generated/<folder>/` de ce
paquet (`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Les modifications se
font donc ici, jamais dans le montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 49b62ff9b068 -->

Chaque fichier est un script classique qui définit une seule variable globale. Le point d’entrée public est
`src/common/layout_editor/editor_model.js` (`LAYOUT_EDITOR_MODEL`), qui lit
`src/common/layout_composer/source_model.js`, `source_compiler.js`, `target_compiler.js` et les tables
générées de `_generated/`. Les scripts purs (sans DOM ni fetch) sont dans `src/common/`. Ceux qui ont besoin
d’un navigateur sont dans `src/web/` : `layout_editor/workspace.js` (IndexedDB),
`layout_editor/unicode_names.js` et `layout_composer/target_export.js` (téléchargements). Leurs liens
relatifs vers les utilitaires d’interface partagés de l’application se résolvent dans le montage.

npm reçoit les scripts purs réunis en un seul module ES. Il exporte le modèle d’édition sous le nom `editor`,
et la lecture et l’export des fichiers sous le nom `files`.

## Données

<!-- translates: 5de46d951416 -->

Aucune donnée du paquet n’est écrite à la main : ses tables viennent du registre des dispositions, des
tables de codes de touches et du générateur. Elles passent par les générateurs de code de `tools/codegen/`
(`codegen-layout-editor-*`, `codegen-layout-composer-data-js`, `codegen-layer-editor-data-js`,
`codegen-unicode-names`, `codegen-kbd-setup-stub-js`), qui écrivent `_generated/<folder>/`. Le programme
d’installation de base pour Windows, `_generated/layout_editor/ergopti-layout-setup.exe`, est construit par
makensis 3.10-2 ; la CI le régénère.

## Tests

<!-- translates: a0dd3b8bdb29 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:layout-editor-model
npm run test:layout-composer-model
npm run test:layer-editor-model
npm run test:layout-editor-target-exports
```

Ils se trouvent encore dans `tools/test/` et n’ont besoin que de Node, quelle que soit la plateforme.

## Comment ajouter…

<!-- translates: e6b400a24ffc -->

- Une opération d’édition : modifier `src/common/layout_editor/editor_model.js` et ses cas dans
  `tools/test/test-layout-editor-model.cjs`, puis lancer `npm run gen`.
- Une cible d’export : modifier `src/common/layout_composer/target_compiler.js` et
  `src/web/layout_composer/target_export.js`, et ajouter un cas dans
  `tools/test/test-layout-editor-target-exports.cjs`.
