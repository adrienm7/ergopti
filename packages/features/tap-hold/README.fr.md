<!-- packages/features/tap-hold/README.fr.md -->

# @ergopti/tap-hold

<!-- translates: 0c10ebcbf37d -->

Des touches tap-hold pour le navigateur : sur une même touche, un appui bref et un appui long font deux choses, et de simples événements clavier suffisent à trancher.

## Rôle

<!-- translates: ee2c5dea56b3 -->

Le site permet d’essayer en direct les touches tap-hold d’Ergoptia. Ce paquet est le portage pour
navigateur du moteur Linux (`packages/features/tap-hold/src/linux/engine/engine.lua`), qui suit les
raccourcis de Windows. Il est pur : à partir des événements de touches physiques et de leur heure,
il renvoie les touches, les actions et les changements de couche que recevraient les applications.
Il ne dessine rien, ne lit pas le DOM et ne consulte jamais l’horloge. L’appelant décide de ce
qu’une touche tape dans une disposition, de ce que fait une action du catalogue et de ce que
contient la couche de navigation. Cet appelant, ce sont les modules des dispositions, des actions et des
couches.

Le même dossier contient la partie propre à l’application de bureau, que le paquet npm laisse de côté. Les règles que
partagent macOS et Linux sont dans `src/common/`, et le code de chaque pilote dans `src/<os>/`. Les réglages livrés sont
dans `catalog/common/`, et les cas que rejouent tous les pilotes dans `tests/common/unit/`. L’application les charge
encore depuis ses dossiers `tap_hold/`, des copies générées de ce paquet : les modifications se font ici.

## API publique

<!-- translates: c3eb8d7c92af -->

Le point d’entrée public est `src/web/index.js`.

`createTapHoldEngine(options)` renvoie un moteur. Ses options :

- `defaults` (obligatoire) : `TAP_HOLD_DATA`.
- `bindings` (obligatoire) : associe un identifiant du catalogue à
  `{ tap?, hold?, hold_layer?, threshold_ms, enabled? }`, comme dans le corpus de décisions
  commun. Le champ `tap` est une touche (`enter`, `tab`, `backspace`, `escape`, `delete`, `space`,
  `caps_lock`), `one_shot_shift`, `none` ou l’identifiant d’une action du catalogue ; sans lui, la
  touche garde son effet normal. Le champ `hold` réunit par `+` les modificateurs du sélecteur
  d’appui long.
- `loneTapMaxMs` (`tap_holds.lone_modifier_tap_max_ms`) et `oneShotTimeoutMs`
  (`tap_holds.sticky_timeout_ms`, 0 = sans limite) : en leur absence, les valeurs
  par défaut communes s’appliquent.
- `keyText(key)`, `planText(text)`, `oneShotResult(char)` : obligatoires dès qu’une
  touche sert de Maj rémanente. `planText` renvoie
  `[{ key, mods: ['shift'|'altgr'] }]` ou `null`.
- facultatives : `layerMaps(layer, key)`, `tapBlocked(action)`, `capsLocked()`,
  `titleCase(text)`.

Le moteur et les autres exports :

- `engine.process({ type: 'down'|'up'|'repeat', key, at })` et `engine.tick(at)` renvoient un
  tableau d’événements. Les touches qui parviennent aux applications, y compris les modificateurs
  des appuis longs, y sont des `{ type: 'down'|'up'|'repeat', key, handoff? }`. Un texte que la
  disposition ne peut pas taper donne `{ type: 'text', text }`. L’événement `{ type: 'mask' }`
  marque l’endroit où les pilotes pressent F24 pour qu’Alt seul n’ouvre aucun menu. Les autres
  sont `{ type: 'action', action, binding }`, `{ type: 'layer', layer, active }`,
  `{ type: 'layer_key', layer, key, edge }` et `{ type: 'one_shot_shift', until }`. Il faut
  appeler `tick(at)` avant chaque événement et depuis un minuteur ; `at` ne recule jamais.
- `engine.activity()` (un clic ou la molette), `engine.releaseAll()`,
  `engine.snapshot(at)`, `engine.handles(key)`.
- `createKeyNames(TAP_HOLD_DATA)` : `keyOfCode(KeyboardEvent.code)`, `codeOfKey(key)`,
  `modifierRole(key)`. Une touche du catalogue porte son identifiant du catalogue, et
  toute autre touche, son code.
- `createStrokeReader(TAP_HOLD_DATA).read(events)` donne des frappes `{ key, mods }`, que
  `spellStroke` écrit comme dans le corpus (`ctrl+shift+KeyA`).
- `recommendedBindings()` (le préréglage Ergopti livré),
  `createOneShotResult(data, magicChar)`, `TAP_HOLD_DATA`, `tapMaxMs`, `titleCase`.

Une touche dont l’appui long est un modificateur garde l’effet de son appui bref si elle est
relâchée seule avant `loneTapMaxMs` (500 ms par défaut), même après son `threshold_ms`. C’est que personne
ne maintient Ctrl tout seul exprès. Avec `loneTapMaxMs: 0`, le seuil redevient strict.

`recommendedBindings()` contient une touche Maj rémanente : un moteur qui l’utilise a donc
besoin de `keyText`, `planText` et `oneShotResult`.

## Données

<!-- translates: 8a201a44dd84 -->

Aucune n’est écrite à la main. `_generated/web/tap_hold_data.js` est généré par
`node tools/build/gen-tap-hold-web-data.cjs` à partir de :

- `packages/features/tap-hold/catalog/common/defaults.toml` (le catalogue, les touches dont les appuis se
  chevauchent, le sélecteur d’appui long, le préréglage) ;
- `_shared/core/timing/data/constants.toml` (la durée minimale d’un appui bref, le délai
  global, l’expiration de la touche rémanente) ;
- le schéma des valeurs et le manifeste des fonctionnalités (les bornes et la valeur par
  défaut du délai de l’appui isolé) ;
- `one_shot_shift.json` ;
- `physical_keys.json` et les `KEY_CODES` du moteur Linux (le KeyboardEvent.code de chaque
  touche).

Ce fichier ne se modifie jamais à la main.

## Tests

<!-- translates: 79ab8da5a8a1 -->

```sh
npm test --workspace @ergopti/tap-hold
```

`tests/web/unit/` contient tous les tests, qui n’ont besoin que de Node. Le fichier
`decision_corpus.test.js` rejoue tous les vecteurs de
`packages/features/tap-hold/tests/common/unit/tap_hold/decision_vectors.json` (dont le contrat Lua fixe le nombre) et de
`thumb_backspace_vectors.json`, les corpus que rejoue aussi la suite Linux. De son côté,
`engine.test.js` vérifie que les données générées sont à jour et teste le comportement propre au
navigateur.

## Ce que le navigateur ne peut pas faire

<!-- translates: e7a1b3c123f3 -->

- De vrais modificateurs du système : le Ctrl ou le Maj d’un appui long n’existe que dans la page.
  Il n’atteint jamais une autre application ni les raccourcis du système (Alt+Tab, Win, le
  lanceur). Les actions `alt_tab_monitor`, `copy`, `paste` et toutes les autres sont renvoyées
  sous forme d’événements ; la page peut seulement montrer ce qu’elles feraient.
- Le navigateur se réserve certaines touches : Ctrl+W, Ctrl+T, Alt+F4, la touche Win et les menus
  d’Alt peuvent ne jamais parvenir à la page. Une combinaison qui les utilise ne peut donc pas y
  être montrée.
- La répétition des touches appartient au système : la page voit la cadence du système, et
  non celle des pilotes.
- Dans un onglet en arrière-plan, les minuteurs sont ralentis : un appui long qui dépend de
  son seuil y attend l’événement suivant.
- macOS : Karabiner tranche une touche à double rôle à l’appui sur la touche suivante, et
  n’a pas de règle sur l’ordre des relâchements. La simulation suit le comportement de
  Windows et de Linux, et devrait le dire ; le corpus énumère les différences de macOS sous
  `divergences`.
- Ne sont pas portés : le partage d’une même touche entre plusieurs claviers, le journal où le
  hook consigne les touches qu’il maintient et les actions de modificateur rémanent. C’est aussi
  le cas des combinaisons et des nombres de répétitions de la couche de navigation, et de la
  combinaison Copilot, qui n’a pas de code de touche unique.

## Comment ajouter…

<!-- translates: f272bbd6515a -->

- Une touche tap-hold : l’ajouter à `[tap_hold.catalog]` avec une colonne `linux` et aux
  `KEY_CODES` du moteur Linux, puis relancer le générateur.
- Pour changer une règle : modifier d’abord les moteurs Windows et Linux, ajouter à
  `decision_vectors.json` un vecteur que rejouent le Lua et ce paquet, puis porter la règle. La
  compilation d’une association se trouve dans `src/web/bindings.js`, et le choix entre appui bref
  et appui long, dans `src/web/events.js`. Ce que tape un appui bref est dans `src/web/taps.js`,
  et la touche Maj rémanente, dans `src/web/one_shot.js`. La porter ensuite dans le Java des
  téléphones, `src/android/engine/`. Son test rejoue les mêmes vecteurs, puis des milliers de suites
  aléatoires auxquelles ce paquet a répondu (`tap-hold-cases.mjs` de l’application Android). Il échoue
  tant que les deux ne sont pas d’accord.
