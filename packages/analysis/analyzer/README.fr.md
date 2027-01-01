<!-- packages/analysis/analyzer/README.fr.md -->

# @ergopti/analyzer

<!-- translates: 1cfd06c35720 -->

Évalue une disposition de clavier sur n’importe quel texte : bigrammes de même doigt, charge des doigts, roulements, distances et une note globale, à côté de celle de QWERTY.

## Rôle

<!-- translates: 2693a24c00ee -->

Un seul moteur note une disposition sur un corpus, pour la page `/lab/comparer` du site comme pour
la fenêtre Lab de l’application. Windows, macOS et Linux partagent la même page WebView. La
conception, les métriques et leurs sources sont décrites dans
[packages/analysis/analyzer/docs/layout-analysis.md](docs/layout-analysis.md). Les corpus viennent
du module corpus, et la géométrie des touches, des tables de codes de touches de l’application.
L’optimiseur (`@ergopti/optimizer`) cherche des dispositions en se fiant à la note de ce moteur.

L’application et le site lisent encore ces fichiers dans le dossier
`layout_analysis/` de l’arborescence d’interface partagée de l’application. Ce
dossier est un montage généré à partir de `src/common/`, `src/web/` et
`_generated/` (`mounts` de manifest/paths.json, section 9.12 du plan de
restructuration). Les modifications se font ici, jamais dans le montage :
`npm run gen` et le hook de pre-commit le réécrivent.

## API publique

<!-- translates: 11836642b01f -->

Le point d’entrée public est `src/common/analysis_engine.js`, un script classique qui définit la
variable globale `LAYOUT_ANALYSIS` (sans DOM ni fetch). Il faut charger avant lui
`_generated/analysis_data.js`, qui définit `LAYOUT_ANALYSIS_DATA` : les doigts, les claviers, les
poids par défaut et la bibliothèque de dispositions que lit le moteur. Le dossier `src/common/`
contient aussi les autres scripts purs (`analyser_scores.js`, `layout_formats.js`, `readers/pdf_text.js`,
`shortcut_typing/shortcut_typing.js`), et `src/web/`, la page du comparateur et les panneaux
intégrés à la fenêtre Lab. Leurs liens relatifs vers les fonctions d’interface partagées de
l’application (`../i18n.js`, `../theme.css`) ne fonctionnent que depuis le montage.

Sur npm, le moteur et ses données, sans la bibliothèque de dispositions, forment
un seul module ES, `dist/index.mjs`, dont les exports nommés sont les membres de
`LAYOUT_ANALYSIS`.

## Données

<!-- translates: 7c0de339b013 -->

Le dossier `catalog/common/` contient les fichiers JSON écrits à la main que lit le générateur de
code :

- `analysis_model.json` : les doigts, les touches de repos, les claviers et les formats ;
- `score_weights.json` : les poids par défaut de la note globale ;
- `layout_library.json` : les dispositions importées et les fichiers écartés ;
- `sources.json` : les références derrière chaque métrique ;
- `layout_credits.json`, `corpora.json`, `board_geometries.json`, `analyser_models.json` et
  `keycraft_reference.json`.

La commande `npm run codegen:layout-analysis-data:js` écrit
`_generated/analysis_data.js` et un fichier `_generated/corpus_<id>.js` par
corpus intégré ; `npm run codegen:hotstring-catalogue:js` écrit
`_generated/hotstring_catalogue.js`.

[docs/research/](docs/research/README.md) rassemble les définitions de métriques
des autres analyseurs et les fonctionnalités qu’ils ont et qui nous manquent.

## Tests

<!-- translates: 03c6ae17b162 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:layout-analysis-engine
```

Les tests du moteur et leurs vecteurs calculés à la main se trouvent encore dans
`tools/test/` et dans le dossier `common/tests/corpus/layout_analysis/` de
l’application. La page du comparateur a sa propre commande,
`npm run test:layout-comparer-page`. Sur tous les systèmes, Node suffit.

## Comment ajouter…

<!-- translates: f595a73eb7eb -->

- Une métrique : la calculer dans `src/common/analysis_engine.js`, lui donner une
  source dans `catalog/common/sources.json`, puis lancer `npm run gen`.
- Une disposition à la bibliothèque : l’ajouter à
  `catalog/common/layout_library.json` (ou relancer l’outil d’import de sa
  collection, dans `tools/build/`), puis lancer `npm run gen`.
- Un poids par défaut : modifier `catalog/common/score_weights.json`, puis lancer
  `npm run gen`.
