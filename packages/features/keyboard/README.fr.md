<!-- packages/features/keyboard/README.fr.md -->

# @ergopti/keyboard

<!-- translates: 53f308d2f1e9 -->

Ce que le clavier fait en plus de taper : CapsWord, la couche de navigation, les combinaisons de touches et les
touches tapées deux fois. Le paquet contient aussi la réaffectation des touches que chaque système demande pour cela.

## Rôle

<!-- translates: 3c6162834fb4 -->

- **CapsWord** tape un mot en majuscules, puis s’arrête tout seul.
- **Les couches** : tant qu’une touche est maintenue, les autres deviennent des flèches, Début, Fin ou un raccourci.
- **Les combinaisons** : deux touches pressées ensemble, ou une touche tapée deux fois, font autre chose.
- **Les symboles autour d’une sélection** : taper une parenthèse entoure le texte sélectionné.
- **La carte du clavier** dit ce que fait chaque touche, pour la fenêtre qui la dessine.

Chaque système atteint les touches à sa façon. Windows passe par les raccourcis d’AutoHotkey, et Linux par son
propre moteur au-dessus d’evdev. Sur macOS, un moteur Karabiner privé fait ce travail : ce paquet l’installe, lui
donne ses règles et le retire. Les fenêtres et les menus restent dans l’application, sous `keyboard/ui/`. Les touches
à double fonction ont leur propre module.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `keyboard/` de la
partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: c766f534bb0e -->

Le point d’entrée public est `src/common/engine/caps_word_auto_off.lua`, la règle qui arrête CapsWord. Le reste de
`src/common/engine/` contient les autres règles que partagent macOS et Linux. La partie propre à chaque pilote est
dans `src/<os>/engine/` et `src/<os>/adapters/`. `src/windows/shared/` contient un fichier AutoHotkey servi par le
dossier partagé des pilotes.

## Données

<!-- translates: 906ad6cbb102 -->

`catalog/common/wrap_symbols/` liste les symboles tapés autour d’une sélection. `catalog/platforms/macos/` contient
les touches et les règles que lit le générateur Karabiner.

## Tests

<!-- translates: 14933eb93cf6 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:caps-word-auto-off-single-source
npm run test:nav-layer-keys
npm run test:keyboard-map-model
```

`tests/common/unit/` contient les cas que les pilotes rejouent. Les tests propres à chaque pilote se trouvent encore
dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: 347049e11dad -->

- Une touche qui arrête CapsWord : modifier `src/common/engine/caps_word_auto_off.lua`, avec un cas dans
  `tests/common/unit/caps_word/auto_off_vectors.json`, que les trois pilotes rejouent.
- Une paire de symboles : l’ajouter à `catalog/common/wrap_symbols/wrap_symbols.json`.
