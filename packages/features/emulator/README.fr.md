<!-- packages/features/emulator/README.fr.md -->

# @ergopti/emulator

<!-- translates: 829d47305fd1 -->

Pour taper dans une page web comme si un logiciel remappait le clavier. Une disposition avec ses touches mortes, des couches, CapsWord, des touches tap-hold et des abréviations se combinent en simples modifications d’un champ de texte.

## Rôle

<!-- translates: 82a81c7a8a38 -->

Le site permet d’essayer Ergoptia sans l’installer. Ce paquet fait passer chaque
événement de touche physique par les adaptateurs web, dans l’ordre même des
pilotes, et renvoie les modifications qu’un champ de texte doit appliquer. Il ne
décide de rien lui-même : chaque règle appartient à un adaptateur, et chaque
adaptateur rejoue les corpus de test communs aux pilotes. L’émulation tape donc ce
que tape un pilote.

| Étape                                 | Adaptateur (paquet)                                   | Équivalent de                                     |
| ------------------------------------- | ----------------------------------------------------- | ------------------------------------------------- |
| appui bref ou long                    | `@ergopti/tap-hold`                                   | le moteur Linux (calqué sur Windows)              |
| couche de navigation                  | `createNavLayer` de `@ergopti/keyboard-web`           | le chargeur de couches de chaque pilote           |
| disposition, touches mortes, Ergopti+ | `@ergopti/layouts`                                    | `keylayout_emulation.lua` et son équivalent AHK   |
| CapsWord                              | `createCapsWord` de `@ergopti/keyboard-web`           | `caps_word_auto_off.lua` et le gestionnaire Linux |
| touche de répétition (magique)        | `repeatKey` de `@ergopti/keyboard-web`                | `repeat_key.lua` sur Linux                        |
| hotstrings, familles, Retour arrière  | `@ergopti/hotstrings/web` + `@ergopti/hotstrings-web` | le moteur de hotstrings commun                    |
| typographie                           | `TypographyEngine` de `@ergopti/hotstrings-web`       | les règles de typographie communes                |
| métriques                             | `src/web/recorder.js` de `@ergopti/metrics`           | la référence des métriques et l’analyseur         |

## API publique

<!-- translates: bf59d4125375 -->

Le point d’entrée public est `src/web/index.js`.

```js
import { catalogueEntry, compileLayout, createTypist } from '@ergopti/layouts';
import { applyOps, createEmulator, fromKeyboardEvent } from '@ergopti/emulator';

const entry = catalogueEntry('ergopti_plus');
const typist = createTypist(compileLayout(keylayoutText, entry.keycode_convention));
const emulator = createEmulator({
	typist /*, tapHold, nav, capsWord, repeat, hotstrings, typography, recorder */
});

let state = { value: '', start: 0, end: 0 };
field.addEventListener('keydown', (event) => {
	event.preventDefault(); // the emulation types, never the browser's own layout
	const result = applyOps(state, emulator.keydown(fromKeyboardEvent(event)));
	state = result.state; // write state.value and the selection back to the field
	show(result.rest); // shortcuts, system actions, layer and CapsWord changes
});
field.addEventListener('keyup', (event) =>
	emulator.keyup({ code: event.code, at: event.timeStamp })
);
setInterval(() => apply(emulator.tick(performance.now())), 20); // tap-hold thresholds, CapsWord idle
```

`createEmulator(parts)` : seul `typist` est obligatoire. Les autres éléments sont
facultatifs, pour qu’une page ne charge que ce qu’elle montre :

- `tapHold: { engine, names }` : `createTapHoldEngine(...)` et `createKeyNames(TAP_HOLD_DATA)`.
- `nav` : `createNavLayer({ os, layer })`, où l’on entre par le `hold_layer` d’une
  touche tap-hold.
- `capsWord` : `createCapsWord(compilePolicy(CAPS_WORD_DEFAULTS).policy)` ; l’action
  d’appui bref `caps_word` ou `toggleCapsWord(at)` l’active et le désactive.
- `repeat: { magicKey, delimiterChars, resolve: repeatKey }`.
- `hotstrings: { matcher, undo?, expand? }` : un `HotstringMatcher` construit sur
  `loadCatalogue(...)`, un `ExpansionUndo` et `expandOutput`.
- `typography: { engine, undo }` : un `TypographyEngine` construit sur le
  `catalog/common/typography.json` du paquet des hotstrings, et un `ExpansionUndo`
  qui lui est propre.
- `recorder` : `createRecorder(...)`, qui reçoit chaque caractère tapé, effacé,
  développé ou répété.

Le reste de l’API :

- L’émulateur renvoyé : `keydown(event)`, `keyup(event)`, `tick(at)`, `pointer(kind, at)`
  (un clic), `toggleCapsWord(at)`,
  `reset()`, `buffer`, `layer`. Un clic fait oublier le texte tapé en mémoire et une touche
  morte en attente, et peut arrêter CapsWord. Le temps ne recule jamais, et un élément
  invalide lève une erreur. Chaque appel renvoie des opérations (`OPS`) :
  - `insert {text}` et `delete {count}` : le texte à changer ;
  - `pass {code}` : une touche que gère le navigateur, comme Retour arrière, Entrée ou une
    flèche ;
  - `key {key, mods}` : une frappe de navigation ;
  - `shortcut {mods, char}`, `action {action, labelKey?}`, `layer {layer, active}` et
    `caps_word {active, reason}` : ce que la page exécute ou affiche.
- `fromKeyboardEvent(event)` : convertit un `KeyboardEvent` du navigateur en événement
  de l’émulateur (AltGraph est lu comme l’AltGr de la disposition).
- `applyOps(state, ops)` : applique les opérations à `{value, start, end}` comme le ferait un
  textarea, où une frappe synthétique ne déplace pas le curseur. Celles qu’il ne peut pas
  appliquer sont renvoyées, pour être affichées.
- `textPlanner(model, keyOf)` : la façon dont une disposition tape un texte, pour la
  touche Maj rémanente du tap-hold et pour les démos scénarisées.
- `BROWSER_LIMITS` : les fonctionnalités listées plus bas, par identifiant, avec la
  simulation qui convient à chacune.

### La page de démo

`src/web/demo/` est le plus petit assemblage fonctionnel de tous les adaptateurs, sans framework.
La commande `npm run demo:emulator` la lance depuis la racine du dépôt. Vite, déjà utilisé dans le
dépôt, résout les paquets du workspace et compile le TypeScript de `@ergopti/hotstrings-web`. Le
fichier `vite.config.js` contient les alias dont le site a aussi besoin. Les textes de la démo viennent de
`catalog/languages/english/demo.json`, et son apparence, des propriétés personnalisées déclarées
en haut de `demo.css`, qu’une page peut relier à ses propres variables de design.

## Ce que le navigateur ne peut pas faire

<!-- translates: 17ad570b8e6c -->

| Identifiant (`BROWSER_LIMITS`)      | Raison                                                                                                      | Simulation fidèle                                                                               |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| `os_shortcuts`                      | les combinaisons avec Ctrl, Alt ou Win appartiennent au navigateur et au système                            | afficher la combinaison (`Ctrl + c`, avec le caractère de la disposition) et son effet habituel |
| `system_layout_install`             | une page ne peut ni installer ni choisir une disposition du système                                         | dire que la disposition est émulée par-dessus celle du visiteur                                 |
| `reserved_browser_keys`             | le navigateur garde pour lui Ctrl+W, Ctrl+T, Alt+F4, Win et le menu Alt                                     | le signaler près de la démo ; proposer à l’écran un bouton qui garde AltGr enfoncé              |
| `tap_actions_copy_paste_alt_tab`    | copier, coller et changer de fenêtre agissent hors de la page                                               | une notification qui nomme l’action                                                             |
| `os_key_repeat`                     | le rythme de répétition des touches est celui du système                                                    | aucune n’est nécessaire : les événements de répétition du navigateur sont transmis              |
| `macos_karabiner_semantics`         | macOS tranche un tap-hold à l’appui suivant                                                                 | la démo suit le comportement de Windows et de Linux ; le préciser                               |
| `window_media_system_layer_actions` | déplacement de fenêtres, volume, luminosité, Spotlight                                                      | une notification avec la clé de libellé de l’action et la combinaison qu’envoie le pilote       |
| `layer_call_handlers`               | les fonctions `call:` exécutent du code natif                                                               | une notification avec le libellé de la fonction                                                 |
| `caps_lock_lock`                    | l’état réel de Verr. Maj appartient au système                                                              | taper avec le niveau Verr. Maj de la disposition tant que CapsWord est actif                    |
| `dynamic_hotstrings`                | dates, informations personnelles                                                                            | des valeurs d’exemple tirées de données propres à chaque langue                                 |
| `selection_clipboard_llm`           | variables de la sélection, du presse-papiers et de l’IA                                                     | des valeurs d’exemple tirées de données propres à chaque langue                                 |
| `final_result_and_cascade_limit`    | `@ergopti/hotstrings-web` n’a ni `final_result` ni limite de cascade                                        | une note ; 54 des entrées livrées peuvent s’enchaîner plus loin que sur un pilote               |
| `app_use_and_persistence`           | suivi des applications utilisées, statistiques par application, base des statistiques de frappe, historique | les métriques de la visite seulement, remises à zéro au rechargement                            |

## Données

<!-- translates: 16634e465fd3 -->

`catalog/languages/<language>/demo.json` contient les textes d’exemple et les
libellés de la démo, avec un fichier par langue (l’anglais seulement pour l’instant).
Chaque exemple doit pouvoir se taper avec les dispositions de la démo. Les
adaptateurs ont leurs propres données.

## Tests

<!-- translates: 672239df92f1 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/emulator
```

`tests/web/integration/` tape à travers l’émulateur avec tous les vrais adaptateurs : Ergopti+, le
préréglage tap-hold livré, la couche recommandée, CapsWord, la touche de répétition, la
typographie et les hotstrings livrés. Ces derniers passent par les sources de
`@ergopti/hotstrings-web`, dont Node retire les types au chargement. Ces tests vérifient
l’aiguillage des événements ; la parité de chaque adaptateur avec les pilotes est l’affaire des
tests de son propre paquet.

## Comment ajouter…

<!-- translates: c3736278e6f2 -->

- Une fonctionnalité à l’émulation : lui écrire un adaptateur web dans son propre module, avec son
  test de parité sur le corpus. Il faut ensuite lui transmettre ses événements dans
  `src/web/emulator.js`, ou dans `src/web/typing.js` si elle change le texte tapé. Un scénario
  dans `tests/web/integration/` complète le tout.
- Une langue à la démo : ajouter `catalog/languages/<language>/demo.json` avec les
  mêmes clés que `english/demo.json`.
- Une nouvelle limite du navigateur : l’ajouter à `src/web/browser_limits.js` et au
  tableau ci-dessus.
