<!-- packages/analysis/corpus/README.fr.md -->

# @ergopti/corpus

<!-- translates: 1f79c54345e4 -->

Le corpus que compte l’analyse des dispositions : des textes, des listes de fréquences de mots et des tables de comptage par langue, avec le registre de leurs licences. Installé depuis npm, il donne les fréquences des mots, des lettres, des paires et des triplets de lettres dans sept langues. Chaque table vient avec sa source, sa licence et la mention à citer.

## Rôle

<!-- translates: b69c6604d438 -->

Toute analyse de disposition compte les données de ce corpus. Le Comparateur, le Studio et
l’Optimiseur du Lab y puisent, tout comme les bancs d’essai du site et le Lab de l’application.
C’est aussi le cas des listes de mots de la couche des dictionnaires. Le corpus contient des textes, des
listes de fréquences de mots et des tables de comptage, chacun avec sa source et sa licence. Le
comptage et la notation reviennent au moteur d’analyse ; la liste des corpus intégrés proposés à
l’utilisateur (`packages/layout/layouts/src/common/data/analysis/corpora.json`) et les tables générées
(`tools/codegen/layouts/codegen-layout-analysis-data-js.cjs`) restent du côté du Lab.

Le site publie ce dossier à l’URL `corpus/`, et les applications téléchargent un
texte du corpus du Studio à partir du dossier parent, sur GitHub. Le chemin d’un
fichier dans ce dossier est donc aussi son URL publique sous `corpus/`. Les URL
antérieures au modèle de module (`corpus/original/fr/…`, `corpus/frequency/…`,
`corpus/register.json`) restent servies depuis les nouveaux emplacements, grâce à
la table des chemins publics de `manifest/paths.json`.

## API publique

<!-- translates: e7a9d689ef20 -->

Le point d’entrée public est `src/common/index.js`. Il exporte l’emplacement des données, pour que
personne n’ait à écrire l’arborescence en dur. Ses exports sont `CATALOG_DIR`, `COMMON_DIR`,
`LANGUAGES_DIR`, `LANGUAGES` (les noms des dossiers de langue), `languageDir(name)` (qui refuse
une langue inconnue), `REGISTER_PATH`, `TEXT_SOURCES_PATH`, `COUNT_TABLE_SOURCES_PATH` et
`CODE_DIR`. Les outils du dépôt lisent les mêmes dossiers par les identifiants `corpus`,
`corpus.common` et `corpus.languages` de `manifest/paths.json`.

npm reçoit `src/node/index.js` (`listTables`, `readTable`) et les tables de fréquences dont la
licence est ouverte, sans les textes.

`src/common/conversion_corpus.py` est le script Python que le site propose au
téléchargement : il réécrit un dossier de textes avec les raccourcis d’Ergopti+.

## Données

<!-- translates: 44470f203045 -->

- `catalog/languages/<language>/original/` : les textes d’une langue (`french`,
  `english`, `german`, `spanish`, `italian`).
- `catalog/languages/<language>/frequency/<source>/` : les listes de fréquences de mots (une ligne
  « mot nombre » par mot) et les tables de comptage (au format `ergopti-count-table`) d’une
  langue. Chaque source a son dossier (`leipzig`, `google_books`, `tatoeba`, `opensubtitles_2018`,
  …). Les langues `dutch` et `portuguese` n’ont que cela.
- `catalog/common/code/` : les textes de code, qui n’ont pas de langue naturelle.
- `catalog/common/register.json` : le registre des licences, avec une entrée pour
  chacun des fichiers ci-dessus, désigné par son chemin dans ce dossier. Le
  générateur de l’analyse des dispositions refuse un fichier sans entrée comme une
  entrée sans fichier.
- `catalog/common/text_sources.json` et
  `catalog/common/count_table_sources.json` : les empreintes SHA-256 que les outils
  d’import (`tools/build/imports/import-corpus-texts.cjs`,
  `tools/build/imports/import-count-tables.cjs`) vérifient avant d’écrire un texte ou une
  table de comptage.

## Tests

<!-- translates: ea67a6b8e5a3 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/corpus
```

`tests/common/unit/` contient les tests du point d’entrée, qui n’ont besoin que de
Node sur tous les systèmes. Les contrôles de format et de provenance restent avec
les outils qui lisent les données : `node tools/test/test-corpus-count-tables.cjs`,
`node tools/test/test-corpus-text-sources.cjs` et le générateur de l’analyse des
dispositions (`npm run gen`).

## Comment ajouter…

<!-- translates: c052cabf0283 -->

- Un texte : le placer dans `catalog/languages/<language>/original/` (ou dans
  `catalog/common/code/` pour du code), puis ajouter son entrée à `catalog/common/register.json`
  avec sa source, sa licence, son attribution et son statut. Il reste à l’inscrire dans
  `corpora.json` et à lancer `npm run gen`.
- Un texte du Projet Gutenberg ou de Wikisource : enregistrer son empreinte dans
  `catalog/common/text_sources.json` et lancer
  `node tools/build/imports/import-corpus-texts.cjs --only <output>`.
- Une table de comptage : enregistrer l’empreinte de son archive dans
  `catalog/common/count_table_sources.json`, avec sa destination dans
  `catalog/languages/<language>/frequency/<source>/`, et lancer
  `node tools/build/imports/import-count-tables.cjs`.
- Une langue : créer `catalog/languages/<language>/` et ajouter son nom à
  `LANGUAGES` dans `src/common/index.js`.
