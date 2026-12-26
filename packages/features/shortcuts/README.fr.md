<!-- packages/features/shortcuts/README.fr.md -->

# @ergopti/shortcuts

<!-- translates: 96712569c545 -->

Exécute une action à partir des touches choisies par l’utilisateur. Garde aussi l’ordinateur éveillé, ou l’application
en pause, quand on le demande.

## Rôle

<!-- translates: f7b4f4e68984 -->

- **Raccourcis** : une combinaison de touches lance une action, sur chaque lettre et chaque chiffre du clavier et sur la
  touche ★.
- **Doubles appuis et suites** : une touche tapée deux fois, ou deux combinaisons l’une après l’autre.
- **Mode anti-veille** : l’ordinateur reste éveillé pendant une durée choisie, avec des préréglages et un clic
  automatique qui cherche une image ou un texte.
- **Pause minutée** : l’application s’arrête un moment, puis reprend toute seule.

Les actions elles-mêmes ont leur propre module. C’est aussi le cas des workflows, et des touches CapsWord, des couches
et des combinaisons. Les menus et les fenêtres restent dans l’application.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `shortcuts/` de la partie partagée et
de chaque pilote. Chacun de ces emplacements est un montage généré à partir de ce paquet (`mounts` dans
manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet près, les noms des
modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se font ici, jamais dans un
montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: 31f067a52680 -->

Le point d’entrée public est `src/common/engine/assignment.lua`, la règle qui relie des touches à une action. À côté,
`sequences/` et `keep_awake/` contiennent les doubles appuis, les suites et le mode anti-veille. La partie propre à
chaque pilote est dans `src/<os>/engine/` et `src/<os>/adapters/`. Le dossier
`src/windows/shared/` contient un fichier AutoHotkey servi par le dossier partagé des pilotes. Les copies Lua des
données sont dans `_generated/common/`.

## Données

<!-- translates: 29eb9e6c01d6 -->

`catalog/common/` contient la grammaire des suites de touches, les préréglages du mode anti-veille et leur
bibliothèque. On y trouve aussi les réglages de départ du clic automatique et les langues que connaît la lecture de
l’écran.

## Tests

<!-- translates: 77efd88b3f42 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:shortcut-sequences-corpus
npm run test:auto-click-resize-vectors
```

`tests/common/unit/` contient les cas que les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore
dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: c65b073026ea -->

- Un préréglage du mode anti-veille : l’ajouter à `catalog/common/keep_awake_library.json`, que lisent tous les pilotes.
- Une règle des suites de touches : modifier `src/common/engine/sequences/`, avec un cas dans
  `tests/common/unit/shortcuts/sequence_vectors.json`.
