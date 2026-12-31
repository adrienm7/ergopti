<!-- packages/services/search/README.fr.md -->

# @ergopti/search

<!-- translates: 769a566f28c7 -->

Trouve ce que quelqu’un veut dire dans une liste, avec ses propres mots, ses fautes de frappe et ses plaintes, et dit
pourquoi chaque résultat répond.

## Rôle

<!-- translates: 6e110d46bd09 -->

Une seule recherche pour toutes les listes du projet. Ses trois versions donnent les mêmes réponses : JavaScript (les
pages des ordinateurs, le site, npm), Java (Android) et Swift (iOS). Elle ne connaît ni réglages, ni téléphones, ni
claviers : la liste lui est donnée. Le dessin des résultats reste à qui l’appelle, et le texte entier des longues pages
reste à Pagefind.

Elle essaie d’abord le même mot, puis la même racine, le début et le même son. Elle cherche enfin une faute de frappe :
une lettre jusqu’à sept, deux à partir de huit. Une touche voisine de la bonne compte pour moitié quand les voisines de
la disposition sont données. La casse, les accents et les ligatures ne comptent jamais. Une entrée vaut ce que ses mots
répondent ensemble, et ce que répond le meilleur de ses textes.

Les vecteurs de mots manquent exprès. La mesure porte sur les réglages des téléphones, avec 116 questions mises de côté,
fastText et ConceptNet Numberbatch, et 64 nombres par mot. Avec les synonymes déjà là, ils ne mettent pas plus de bonnes
réponses en premier. Ils en amènent une ou deux de plus dans les trois premières. Ils pèseraient environ 2,6 Mo par
langue, sous une licence qui impose le partage à l’identique.

## API publique

<!-- translates: 6b7574e1a816 -->

- `createIndex(entries, { near, tuning })` lit la liste une fois. Une entrée est `{ id, title, language, description,
synonyms, keywords, section }`, les quatre derniers facultatifs. `near` donne les lettres autour de chaque lettre de la
  disposition utilisée. À créer quand la recherche s’ouvre, pas avant.
- `index.search(query, { limit })` donne les meilleurs d’abord : `id`, `language`, `score` (de 0 à 1), `sure`,
  `reasons` et `highlights`. Chaque raison dit le mot tapé (`word`) et le champ (`field`). Son genre `kind` est
  `word`, `start`, `stem`, `slip` ou `synonym`. `highlights` donne le début et la fin de chaque partie du titre et de la
  description.
- `languages` liste les langues dont elle a les mots, et `split(text)` donne les mots d’un texte tels qu’ils sont
  comparés.

Deux entrées peuvent avoir le même `id`, une par langue : la recherche répond alors dans les deux langues, une fois
chacune. Un résultat qui n’est pas `sure` se montre comme un « peut-être » : il répond trop peu, ou laisse sans réponse un
tiers des mots qui comptent. Le nombre de résultats s’annonce, et les
parties trouvées ne se marquent pas par la couleur seule : `mark`, avec du gras ou un souligné.

Sur Android, `new SearchIndex(entries, near).search(query)` dans `ergopti.search` ; sur iOS, `SearchIndex(entries, near:)`
dans le paquet Swift `ErgoptiSearch`. Une page charge les quatre scripts de `src/common/` dans l’ordre `text.js`,
`words.js`, `entries.js`, `index.js`, puis appelle `SEARCH_ENGINE.create(entries, { languages, tuning, near })`.

Les longues listes de titres courts passent aussi. Mesure faite sur un cœur d’un serveur, avec des titres de trois mots pris
parmi 3 300 mots. Une liste de 10 000 entrées est lue en 90 ms environ, et une recherche y prend 4 ms. Pour 30 000 entrées,
compter 180 ms et 10 ms. L’index est lu une fois : pour ajouter ou retirer une entrée, il se refait.

## Données

<!-- translates: fc79e6816e65 -->

- `catalog/common/tuning.json` : ce que vaut chaque genre de réponse.
- `catalog/common/languages/<code>.json` : les mots de chacune des 21 langues. La liste `empty` contient
  ceux qui ne disent rien seuls. Les terminaisons (`endings`) laissent au moins `root` lettres. Les sons (`sounds`) font
  trouver un mot écrit comme il s’entend. Le français et l’anglais sont mesurés ; les autres ne sont tenus que par les cas partagés.
- `_generated/` : les mêmes données pour Java et Swift, écrites par `tools/build/gen-search-data.cjs` (`npm run gen`).

Les synonymes appartiennent à qui appelle la recherche : ceux des réglages des téléphones sont dans
`packages/features/touch-keyboard/catalog/common/settings/search.json`.

## Tests

<!-- translates: 09c177e0263a -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/search
npm run test:search-ports
npm run test:settings-search
```

`tests/common/unit/search_cases.json` contient les cas partagés. `test:search-ports` les rejoue sur le moteur Java et, là
où Swift est installé, sur celui de Swift. Il y ajoute 430 questions, et chaque note doit être la même.
La commande `test:settings-search` mesure la recherche sur les questions écrites pour les réglages des téléphones, et la tient à ses
planchers.

## Comment ajouter…

<!-- translates: 18df71a33cdd -->

- Pour qu’une recherche trouve plus : ajouter ce que les gens disent aux `synonyms` de l’entrée, puis lancer
  `npm run test:settings-search -- --missed` pour les réglages. Ne jamais ouvrir les questions `*_held.json` : elles sont
  la preuve.
- Une langue : un fichier dans `catalog/common/languages/`, une entrée et un cas dans `search_cases.json`, puis
  `npm run gen`.
- Une règle : le cas d’abord, puis les trois moteurs ; `npm run test:search-ports` dit où ils se séparent.
