<!-- packages/features/gestures/README.fr.md -->

# @ergopti/gestures

<!-- translates: f3ce5e423b71 -->

Transforme les tapotements et les balayages du pavé tactile en actions choisies par l’utilisateur. Le paquet réunit
les règles partagées de direction, de pas et de sensibilité, ainsi que le lecteur et le moteur de chaque pilote.

## Rôle

<!-- translates: 147ebb6f9733 -->

Chaque pilote lit le pavé tactile à sa façon :

- sur Windows, les entrées brutes et les réglages du pavé tactile de précision ;
- sur macOS, les trames multipoints privées du système ;
- sur Linux, les emplacements multipoints d’evdev.

Ce paquet contient ces lecteurs et les règles qu’ils partagent. Elles disent quand un déplacement devient une
direction, quand un geste continu avance d’un pas, et quelle est la sensibilité d’un balayage. Il contient aussi le
moteur qui lance l’action de chaque geste. Les menus des gestes et les avis de conflit sont des vues : ils restent
dans l’application, comme le catalogue des actions.

Les pilotes chargent encore ces fichiers depuis l’arborescence de l’application, dans le dossier `gestures/` de la
partie partagée et de chaque pilote. Chacun de ces dossiers est un montage généré à partir de ce paquet
(`mounts` dans manifest/paths.json, plan de restructuration, section 9.12). Comme il est identique à l’octet
près, les noms des modules Lua, les inclusions AutoHotkey et les bundles n’ont pas changé. Les modifications se
font ici, jamais dans un montage, que `npm run gen` et le hook pre-commit réécrivent.

## API publique

<!-- translates: af98fe8cd7f3 -->

Le point d’entrée public est `src/common/direction.lua`, qui reconnaît une direction. La règle des pas est dans
`src/common/incremental.lua`, les choix de sensibilité dans `src/common/sensitivity.lua`. La règle du doigt posé en
retard est dans `src/common/contact_join.lua`.

Windows a sa version AutoHotkey des deux premières (`src/windows/engine/direction.ahk` et `incremental.ahk`), qui
rejoue les mêmes cas. La partie propre à chaque pilote est dans `src/<os>/engine/` et `src/<os>/adapters/`.

Les règles partagées lisent `settings.engine.value_check` dans la partie partagée de l’application. Les moteurs des
pilotes utilisent aussi ses modules de journal, de réglages et de raccourcis.

## Données

<!-- translates: c4acc01c6562 -->

`src/windows/adapters/precision_touchpad_registry.toml` liste les réglages du pavé tactile de Windows que le pilote
sauvegarde et modifie. `tools/codegen/actions/codegen-touchpad-registry.cjs` en écrit la version AutoHotkey. Les gestes
disponibles et leurs valeurs par défaut sont des réglages du manifeste des fonctions de l’application.

## Tests

<!-- translates: 5678602dff0f -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm run test:gesture-slots-single-source
```

`tests/common/unit/` contient les cas de direction et de pas que les trois pilotes rejouent.
`test:gesture-defaults-single-source` vérifie les valeurs par défaut. Les tests de gestes d’un pilote se trouvent
encore dans son dossier `tests/` et s’exécutent sur son propre système.

## Comment ajouter…

<!-- translates: 3da95a55ce43 -->

- Une règle de direction ou de pas : modifier ensemble `src/common/direction.lua` ou `incremental.lua` et sa
  version AutoHotkey, avec un cas dans `tests/common/unit/`.
- Un réglage du pavé tactile de Windows : l’ajouter à
  `src/windows/adapters/precision_touchpad_registry.toml`, puis lancer `npm run gen`.
