<!-- packages/features/ergotype-engine/README.fr.md -->

# @ergopti/ergotype-engine

<!-- translates: 7e27ecf380f8 -->

Le moteur de l’entraîneur de frappe : les frappes d’une disposition, des exercices tirés des fréquences du corpus, la session de frappe, stricte ou en insertion, et ses mesures. Il n’a besoin ni de page, ni de minuteur : chaque appel reçoit l’heure, et un test rejoue une session à l’identique.

## Rôle

<!-- translates: 3cb5eddd2181 -->

C’est le moteur d’Ergotype, l’entraîneur de frappe (dont le nom est défini dans
`manifest/products.json`). À partir d’une disposition de la bibliothèque du Lab,
il trouve les frappes physiques de chaque caractère. Il compose les exercices
(rangées, mains, doigts, bigrammes, mots les plus fréquents, passages d’un texte)
avec les fréquences du module corpus. Il tient enfin la session de frappe et la
mesure. En mode strict, une mauvaise touche est refusée ; en mode insertion, il
faut l’effacer. Quand un hotstring ou la touche de répétition d’un pilote remplace
du texte en moins de `REPLACE_MS`, ce n’est pas compté comme une erreur.

Ce moteur relie des modules existants et leur laisse :

- la lecture d’un appui à travers une disposition, confiée au simulateur de frappe
  de l’outil « Essayer » du Lab (`layout_try/typing.js`), que fournit l’appelant ;
- les mots par minute, calculés par la référence du moteur de métriques
  (`metrics_wpm.js`, l’équivalent de `metrics.lua`), que fournit aussi l’appelant ;
- les comptages de mots, de bigrammes et de caractères, ainsi que les textes, qui
  viennent du module corpus (par le `corpus_files.js` du Lab) ;
- le dessin du clavier, confié à `@ergopti/keyviz` (ce module ne fait qu’écrire son
  modèle à partir des rangées de la bibliothèque) ;
- la page, qui appartient à l’application Ergotype (`apps/ergotype`).

## API publique

<!-- translates: 615354e13d36 -->

Le navigateur charge les cinq scripts classiques de `src/common/engine/`, qui définissent chacun
une variable globale :

- `TYPING_TRAINER_KEYS` (keys.js) : `strokeIndex`, `typableBy`, `emulatedInput` ;
- `TYPING_TRAINER_DRILLS` (drills.js) : `DRILLS`, `allowedKeys`, `words`, `passage`, `seeded` ;
- `TYPING_TRAINER_SESSION` (session.js) : `MODES`, `REPLACE_MS`, `create` ;
- `TYPING_TRAINER_STATS` (stats.js) : `measure` ;
- `TYPING_TRAINER_BOARD` (board.js) : `keyvizModel`, `marks`, `drawing`.

L’arborescence du Lab les sert par le montage de
`manifest/paths.json`.

Le point d’entrée pour Node est `src/common/index.js`. Sa fonction `load()` lit les mêmes
scripts dans un seul contexte et renvoie `{keys, drills, session, stats, board}`. npm reçoit les
mêmes cinq objets, sous les mêmes noms, dans un seul module ES.

## Données

<!-- translates: 7ee501e4e8b0 -->

Aucune. Les fréquences et les textes viennent du module corpus, et les
dispositions, de la bibliothèque du Lab.

## Tests

<!-- translates: 215d28718524 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/ergotype-engine
```

`tests/common/unit/` teste la session, les statistiques et les exercices sur des
données synthétiques, avec Node seul, sur tous les systèmes. Le test d’intégration
de l’application Ergotype (`test-ergotype.cjs`) rejoue le moteur avec la vraie
bibliothèque, le vrai corpus et keyviz.

## Comment ajouter…

<!-- translates: 80aef12dcf02 -->

- Un exercice : ajouter son identifiant à `DRILLS` dans `src/common/engine/drills.js`, puis son
  libellé `typing_trainer.drill.<id>` dans toutes les langues (skill i18n). S’il se limite à
  certaines touches, les déclarer aussi dans `allowedKeys`.
- Une langue : ajouter son corpus de fréquences à `LANGUAGE_CORPORA`, dans la page
  de l’application, et son libellé `typing_trainer.language.<id>` ; le mélange des
  langues lui donne son poids.
