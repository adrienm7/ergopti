<!-- packages/analysis/optimizer/README.fr.md -->

# @ergopti/optimizer

<!-- translates: 0f3451a8909b -->

Cherche de meilleures dispositions de clavier en échangeant des touches, guidé
par la note de l’analyseur, pour le Lab et pour la page de l’optimiseur du site.

## Rôle

<!-- translates: f141ca3751df -->

L’optimiseur explore des échanges de touches, notés par `@ergopti/analyzer`, pour
la page `/lab/optimiser` du site et la fenêtre Lab de l’application sur Windows,
macOS et Linux. Sa conception est décrite dans
[packages/analysis/optimizer/docs/layout-optimizer.md](docs/layout-optimizer.md).

L’application et le site lisent encore ces fichiers dans le dossier
`layout_optimizer/` de l’arborescence d’interface partagée de l’application. Ce
dossier est un montage généré à partir de `src/common/` et `src/web/` (`mounts` de
manifest/paths.json, section 9.12 du plan de restructuration). Les modifications
se font ici, jamais dans le montage : `npm run gen` et le hook de pre-commit le
réécrivent.

## API publique

<!-- translates: 83d0d5ea8faa -->

Le point d’entrée public est `src/common/optimizer_core.js`, un script classique sans DOM ni
fetch, qui définit le problème de recherche, ses mouvements et sa règle d’acceptation. Le dossier
`src/web/` contient la page, le code qui lance la recherche et le worker. Ce dernier charge le
cœur à côté du moteur de l’analyseur, par les chemins relatifs du montage.

## Données

<!-- translates: 945b7b1e4061 -->

Aucune.

## Tests

<!-- translates: e01b5e610be1 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:layout-optimizer
```

La recherche a sa propre commande, `npm run test:layout-optimizer-search`, et la
page aussi, `npm run test:layout-optimizer-page`. Les tests se trouvent encore dans
`tools/test/`. Sur tous les systèmes, Node suffit.

## Comment ajouter…

<!-- translates: 5f5b4ce3f724 -->

- Un mouvement ou une contrainte de recherche : modifier
  `src/common/optimizer_core.js` et ses cas dans
  `tools/test/test-layout-optimizer-search.cjs`, puis lancer `npm run gen`.
- Un réglage de la page : modifier `src/web/optimizer_page.js` et
  `src/web/index.html`, puis lancer `npm run gen`.
