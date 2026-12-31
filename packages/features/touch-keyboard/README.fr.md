<!-- packages/features/touch-keyboard/README.fr.md -->

# @ergopti/touch-keyboard

<!-- translates: d0463d55ec92 -->

Tous les emojis d’Unicode, avec une recherche en sept langues, et les données d’un clavier de téléphone.

## Rôle

<!-- translates: 3b55ab975c41 -->

Un clavier de téléphone sur Android et un autre sur iOS sont deux programmes, dans deux langages, qui doivent
proposer la même chose. Ce que chacun écrirait de son côté, ce sont des données, et elles sont ici une seule fois. Le
dessin, le toucher et le texte restent dans chaque application.

Les ordinateurs en lisent une partie : leur sélecteur d’emojis prend les emojis, leurs noms et
`src/common/emoji_catalogue.js`, qui les cherche comme les téléphones. Rien d’autre ici n’arrive dans ces applications.

## API publique

<!-- translates: 08a28dcf9207 -->

Les fichiers de `catalog/common/`. La construction de chaque application les copie ou en fait des constantes ; aucun
n’est téléchargé ni modifié sur le téléphone.

npm reçoit `src/node/index.js` (`listEmoji`, `searchEmoji` et `LANGUAGES`) et ces fichiers. Les fichiers JSON sont
`@ergopti/touch-keyboard/data/shapes.json`, `look.json`, `themes.json`, `arrangements.json` et
`hotstrings.json`. Le reste ne part pas sur npm, car seules les applications le lisent. Ce sont les claviers à grandes
touches, leurs codes et les ordres de la dictée. Ce sont aussi les règles de la frappe (`caps_word.json`,
`dates.json`, `gestures.json`, `mail.json` et `typing.json`).

## Données

<!-- translates: 13e7eab75794 -->

- `emoji/list.txt` : tous les emojis d’Unicode, par groupe, avec leur nom français et leurs couleurs de peau. La
  première ligne donne les versions.
- `emoji/words.txt` : une ligne par emoji de la liste, dans le même ordre : ses noms en sept langues, `|`, puis les
  autres mots qui le trouvent, sans accents ni majuscules.
- `emoji/names/` : un fichier par langue des applications d’ordinateur, une ligne par emoji de la liste. Elle contient son
  nom tel qu’il s’écrit, puis `|` et les mots absents de `words.txt`. Une langue de `words.txt` commence par `#` et la
  place de ses noms dans ce fichier. Une ligne y reste vide quand le nom s’y lit déjà tel qu’il s’écrit.
- `emoji/license.txt` : la licence de ces fichiers, que chaque application emporte.
- `emoji.json` : les emojis que la plupart des gens écrivent le plus, et les noms des groupes et des couleurs de peau.
- `tuning.json` : les nombres qui règlent les deux claviers (distances, délais, limites) et quelques courtes listes.
- `texts.json` : les textes que les deux claviers montrent hors des réglages ; le code remplit un mot entre accolades.
  Android compile ces deux fichiers, et `codegen-phone-constants-swift.cjs` en fait des constantes de Swift.
- `mail.json` : combien d’adresses e-mail tapées sont gardées, et les domaines proposés après un « @ ».
- `gestures.json` : ce que peuvent faire des doigts qui bougent ensemble, et une touche qui n’écrit rien avec Majuscule
  ou AltGr.
- `shapes.json` : les claviers au choix et les touches de chaque rangée, nommées par leur place (`KeyboardEvent.code`).
  Il contient aussi les signes de la page ?123 et la place des touches de bord sur un clavier de lettres seules.
- `arrangements.json` : ce que l’utilisateur peut mettre autour des lettres. Ce sont les touches qui ont une action, les
  dernières rangées et les centres tout faits, et ce qui complète la rangée des chiffres.
- `look.json` : les accents, les thèmes, les jeux de couleurs tout faits et les styles des touches. Les autres couleurs
  dérivent d’un accent et d’un neutre, puis bougent jusqu’au contraste donné ici.
- `themes.json` : les thèmes tout faits, par groupe, de six couleurs chacun, lisibles à 7:1 tels qu’ils sont écrits.
- `boards/` : les claviers à grandes touches, un fichier chacun, et leurs chiffres ([méthode](docs/boards.md)).
  `build-boards.cjs` (`tools/codegen/touch-keyboard/`) place leurs lettres et les écrit ; les touches elles-mêmes sont
  dans `board-designs.cjs`.
- `morse.json`, `braille*.json`, `chords.json` et `loops.json` : ces codes, pour les claviers qui écrivent avec eux
  ([comment](docs/ways.md)).
- `pen.json` : les poids qui lisent une lettre dessinée au doigt, et combien ils en lisent ; `train-pen.cjs` l’écrit.
- `statistics.json` : les périodes et les chiffres de la page des statistiques de frappe ; les durées qui décident d’une
  pause sont celles des ordinateurs.
- `practice.json` : les mots de l’entraînement sur ces claviers.
- `hotstrings.json` : les familles de hotstrings qu’un téléphone propose, leur nom, un exemple, et si chacune est
  activée tant que l’utilisateur n’a rien choisi.
- `feedback.json` : ce que reçoivent la main et l’oreille. Il nomme ce qui peut arriver, le plus important en premier. Il
  contient les vibrations toutes prêtes, les recettes des sons, calculés sur le téléphone et jamais enregistrés, et les
  styles qui règlent tout d’un coup.
- `typing.json` : les titres qu’un nom suit après leur point, les unités qu’une espace insécable lie à leur nombre
  et les mots qu’un trait d’union joint. Il dit aussi ce qui commence une ligne de liste.
- `settings/pages.json` et `settings/choices.json` : les pages de réglages, leurs sections et leurs lignes avec la valeur
  de départ de chacune, et les listes où l’on choisit. Ce que seul le code sait dessiner y a un `slot`.
- `settings/profiles.json` : les ensembles de réglages tout faits que les deux téléphones proposent comme point de départ.

## Tests

<!-- translates: b463bb48d6a7 -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:touch-keyboard-data
```

Il tient les fichiers entre eux et avec les catalogues qu’ils nomment.
Les cas d’un signe tapé sur une sélection sont dans `tests/android/unit/wrap_vectors.json`. Ceux de la majuscule que Maj
donne de lui-même sont dans `capital_vectors.json`, ceux d’un appui long sur un mot de la barre dans
`held_word_vectors.json`. Ceux des vibrations et des sons sont dans `feedback_vectors.json`. Les tests de chaque clavier de téléphone y répondent.

## Comment ajouter…

<!-- translates: e38053f82738 -->

- Les emojis d’une nouvelle version d’Unicode : changer les versions dans `make-emoji.mjs`, parmi les outils de
  l’application Android, puis le lancer. Il écrit `list.txt`, `words.txt` et `names/`.
- Un réglage : ajouter sa ligne dans `settings/pages.json`, avec sa valeur de départ. Le test refuse une application qui
  le lit avec une autre.
- Une vibration, un son ou un style : l’ajouter dans `feedback.json`, avec son anglais dans `settings/en.json`. Le test
  tient chacun dans ses limites. La page des réglages, les listes et les fichiers partagés le trouvent à la construction
  suivante.
- Un choix dans une liste : ajouter son `id` et son `name` dans le fichier JSON ; Android trouve les deux à la
  construction suivante. Un id est enregistré sur les téléphones : il ne change plus ensuite.
