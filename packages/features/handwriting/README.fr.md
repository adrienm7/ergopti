<!-- packages/features/handwriting/README.fr.md -->

# @ergopti/handwriting

<!-- translates: 790fe861f246 -->

Lit ce qu’un stylo ou un doigt écrit sur un téléphone et le change en mots, sur l’appareil.

## Rôle

<!-- translates: c1288b95ee2f -->

La zone d’écriture des claviers de téléphone prend la place des touches. Ce paquet lit son encre : des mots entiers,
plusieurs par ligne, avec leurs accents, leurs capitales, les chiffres et les signes courants. Rien ne quitte le
téléphone, et l’encre est oubliée une fois lue.

Un petit réseau entraîné ici donne à chaque moment de l’encre les lettres possibles. Les mots que le clavier connaît
déjà choisissent ensuite parmi elles, avec ce que l’utilisateur tape souvent. Le reste, comme l’ouverture de la zone ou
l’écriture dans le champ, est dans l’application.

Ce qu’il ne sait pas encore lire : les langues sans mots dans le clavier, les alphabets autres que l’alphabet latin,
et ce qui s’écrit de droite à gauche.

## API publique

<!-- translates: f090640360ee -->

`src/android/engine/` et `src/ios/engine/` contiennent le même moteur, en Java et en Swift. La classe `Ink` est ce qui a
été écrit. Le lecteur, `Reader`, donne ses mots avec leurs lectures, la plus probable d’abord. Un trait qui commande au
lieu d’écrire est reconnu par `Gesture`. Enfin, `Tree` est ce que le lecteur demande aux mots, que chaque clavier garde
déjà sous sa propre forme.

## Données

<!-- translates: d1a4b8ceef05 -->

- `catalog/common/model.bin` : le réseau, un octet par poids. Il ne se modifie jamais à la main.
- `catalog/common/model.json` : comment il a été entraîné, et ce qu’il lit juste.
- `catalog/common/credits.json` : les écritures dont il a appris, que nomment les réglages des téléphones et la page
  des licences du site.

`tools/codegen/handwriting/train_handwriting.py` écrit les deux premiers à partir des deux fichiers que nomme son
en-tête, avec le même résultat à chaque fois sur la même machine.

## Tests

<!-- translates: 5d150e30fed9 -->

Le test du module se lance depuis la racine du dépôt :

```sh
npm run test:package-units
```

`tests/common/unit/reading.cases.json` contient des encres et des traits, avec ce qu’ils doivent donner.
`npm run test:android` et `npm run test:ios` les rejouent.

## Comment ajouter…

<!-- translates: 2de53d13a47d -->

- Une écriture dont apprendre : la lire dans `tools/codegen/handwriting/ink_sources.py`, la nommer dans
  `catalog/common/credits.json`, entraîner de nouveau le modèle, puis enregistrer les cas qui changent. Sa licence
  doit permettre un programme sous licence MIT.
- Une commande : l’ajouter aux deux fichiers `Gesture`, avec des cas qui la donnent et des cas de lettres qui s’en
  approchent.
