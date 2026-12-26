<!-- packages/layout/layout-optimot/README.fr.md -->

# @ergopti/layout-optimot

<!-- translates: 9ef7b0625976 -->

La disposition de clavier [Optimot](https://optimot.fr) dans le fichier `.keylayout` pour macOS de son auteur. Elle est prête à servir dans une page web, un logiciel d’apprentissage de la frappe ou un convertisseur.

## Rôle

<!-- translates: 749ef492b12d -->

Ce paquet est publié depuis le dépôt d’[Ergopti](https://github.com/adrienm7/ergopti), dont l’application de bureau
propose de télécharger Optimot sur Windows, macOS et Linux : [ergopti.fr](https://ergopti.fr). L’auteur d’Optimot ne
cautionne pas Ergopti.

## API publique

<!-- translates: b3bf65afd446 -->

- `keylayoutUrl` : l’`URL` du fichier `optimot.keylayout`, également exporté sous le nom
  `@ergopti/layout-optimot/optimot.keylayout`.
- `KEYCODE_CONVENTION` : `'iso'`, la convention que demande `compileLayout`. Elle dit comment le fichier numérote la
  touche à gauche du 1 et celle à gauche du Z.
- `LAYOUT_VERSION` : la version d’Optimot. Celle du paquet évolue indépendamment.

## Données

<!-- translates: e996d07bae13 -->

Aucune ici. Le fichier, sa `LICENSE` et sa `NOTICE` appartiennent au registre des dispositions, dans le dossier
`catalog/common/optimot` de `@ergopti/layouts`. Leur liste est dans `publishConfig.include`, et
`tools/ci/publishing/pack-package.cjs` les copie dans le paquet. Le paquet `@ergopti/layouts` publié sur npm ne contient pas ce dossier.

## Tests

<!-- translates: 6375418a9261 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/layout-optimot
```

`tests/common/unit/` vérifie que le point d’entrée, la licence et les fichiers inclus correspondent au registre. Le
contrôle des archives du dépôt installe le paquet et exécute l’exemple ci-dessus.

## Comment ajouter…

<!-- translates: 0ff37aa6aeb7 -->

- Pour passer à une nouvelle version d’Optimot : remplacer `optimot.keylayout`, son `meta.toml` et sa `NOTICE` dans le
  registre, lancer `npm run build:layouts-index`, changer `LAYOUT_VERSION`, puis ajouter une version à ce paquet.
