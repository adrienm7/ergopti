<!-- packages/features/keyboard-web/README.fr.md -->

# @ergopti/keyboard-web

<!-- translates: cf3a4668d6a2 -->

Les adaptateurs des fonctionnalités du clavier pour le navigateur : CapsWord, la couche de navigation, la touche de répétition et la touche magique. Ils rejouent les corpus de test communs aux pilotes.

## Rôle

<!-- translates: 94953a0f8090 -->

L’émulateur du site (`@ergopti/emulator`) permet d’essayer Ergoptia dans la page. Ce paquet lui
fournit les règles du clavier qu’appliquent les pilotes, sous forme de modules ES purs qui
reçoivent des événements horodatés : ni DOM, ni minuteur, ni horloge.

- **CapsWord** : le portage pour navigateur de la règle commune de désactivation automatique
  (`_shared/keyboard/engine/caps_word_auto_off.lua` et son équivalent AutoHotkey), et la session
  que gère autour d’elle le gestionnaire Linux.
- **La couche de navigation** : le fichier de la couche recommandée, résolu pour chaque système par
  le chargeur de référence `tools/lib/keymap-layers.cjs`, et le nombre de répétitions des pilotes.
- **La touche de répétition et la touche magique** : la répétition au milieu d’un mot (`po★` donne
  `poo`) et le caractère magique par défaut de chaque famille de dispositions.

Les hotstrings restent à `packages/features/hotstrings`, et le code qui assemble le tout appelle
`repeatKey()` quand aucune abréviation ne correspond. La décision du tap-hold (quelle touche
maintient une couche) revient à `@ergopti/tap-hold`, et la frappe à travers une disposition, aux
paquets des dispositions. Ce paquet ne contient aucun texte destiné à l’utilisateur : les libellés
sont des clés de traduction.

## API publique

<!-- translates: c4838f1c26dd -->

Le point d’entrée public est `src/web/index.js` ; rien d’autre ne doit être importé depuis
l’extérieur du paquet.

### CapsWord (`src/web/caps_word.js`, `src/web/caps_word_session.js`)

| Export                                                                                                     | Rôle                                                                                                                                                                                     |
| ---------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CAPS_WORD_DEFAULTS`                                                                                       | Les valeurs par défaut de `[shortcuts.caps_word]` dans le manifeste (figées).                                                                                                            |
| `POINTER_KINDS`, `KEY_KINDS`                                                                               | Les types déclarés d’événements de pointeur et de touches sur lesquels un réglage arrête CapsWord.                                                                                       |
| `compilePolicy(values, pointerKinds?)`                                                                     | `{ ok: true, policy }` ou `{ ok: false, reason }`, avec les raisons du Lua.                                                                                                              |
| `endsOnText`, `endsOnKey`, `endsOnKeystroke`, `endsOnChord`, `endsOnPointer`, `idleDelayMs`, `idleExpired` | Les règles de désactivation ; une touche ou un type inconnus lèvent une erreur.                                                                                                          |
| `terminatorRows()`, `withTerminator(list, key, checked)`                                                   | Les lignes du menu et le changement d’une case à cocher, dans l’ordre du catalogue.                                                                                                      |
| `createCapsWord(policy)`                                                                                   | Une session : `activate(now)`, `deactivate()`, `toggle(now)`, `setPolicy(p)`, `typeText(text, now)`, `pressKey(name, now, mods?)`, `pointer(kind)`, `tick(now)`, `deadline()`, `active`. |
| `capsWordKeyName(event.key)`, `pointerKindOfEvent(event)`                                                  | Les événements du navigateur, avec les noms qu’emploient les règles.                                                                                                                     |
| `capsWordText(text)`                                                                                       | La mise en majuscules, point de code par point de code, pour une page sans niveau Verr. Maj.                                                                                             |
| `CAPS_WORD_END`                                                                                            | Les raisons stables pour lesquelles une session se termine.                                                                                                                              |

### Couche de navigation (`src/web/nav_layer.js`)

| Export                          | Rôle                                                                                                                                                                   |
| ------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `NAV_PLATFORMS`, `layerIds(os)` | Les systèmes et les identifiants de couche du fichier recommandé.                                                                                                      |
| `navBinding(os, layer, code)`   | La résolution du chargeur, avec sa forme `canonical` (`keystroke:ctrl+Home`, `call:maximize_window`, `repeat_count:3`, `none`), ou `null` pour une touche sans action. |
| `navAction(id)`                 | Le `group` de l’action dans l’éditeur, son `label_key` et son `repeatable`.                                                                                            |
| `createNavLayer({ os, layer })` | `enter()`, `leave()`, `press(code)`, `held`, `count`.                                                                                                                  |
| `NAV_EMULATION`                 | Ce qu’un appui demande de montrer : `text`, `announce`, `count` ou `none`.                                                                                             |

`press()` renvoie
`{ code, canonical, kind, action, labelKey, group, handler, emulation, chords }`, où `chords` est
ce qu’envoie le pilote une fois le nombre de répétitions appliqué. Un `KeyboardEvent` synthétique
ne déplace pas le curseur : pour `text`, la page applique donc les `chords` (ou l’identifiant
`action`) à son propre modèle de texte.

### Touche de répétition et touche magique (`src/web/repeat_key.js`)

| Export                                                                  | Rôle                                                                                                                                 |
| ----------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| `repeatKey(buffer, magicKey, { delimiterChars, startIsWordBoundary? })` | `{ fires: false }` ou `{ fires: true, replacement, backspaceCount: 1 }`. `buffer` comprend la touche magique qui vient d’être tapée. |
| `defaultDelimiterChars(magicKey)`                                       | Les caractères de fin activés d’origine, avec la touche magique comme caractère absorbé.                                             |
| `layoutMagicKey(baseTextOf)`                                            | La touche par défaut de la famille de dispositions (`ù`, `;`), ou celle du manifeste.                                                |
| `isHotstringWordChar(char)`                                             | La règle des pilotes pour reconnaître un caractère de mot.                                                                           |
| `DEFAULT_MAGIC_KEY`, `MAGIC_KEY_MARKER`, `REPEAT_KEY_ENABLED`           | Les valeurs par défaut du manifeste et le marqueur qu’écrivent les données de hotstrings.                                            |

### Exemple

```js
import {
	CAPS_WORD_DEFAULTS,
	compilePolicy,
	createCapsWord,
	createNavLayer,
	defaultDelimiterChars,
	repeatKey
} from '@ergopti/keyboard-web';

const capsWord = createCapsWord(compilePolicy(CAPS_WORD_DEFAULTS).policy);
capsWord.activate(event.timeStamp);
capsWord.typeText('a', event.timeStamp); // { text: 'A', ended: false, reason: null }
setTimeout(() => capsWord.tick(performance.now()), capsWord.deadline() - performance.now());

const nav = createNavLayer({ os: 'windows', layer: 'nav' });
nav.enter();
nav.press('Digit3');
nav.press('KeyK').chords; // three ArrowLeft chords

repeatKey('po★', '★', { delimiterChars: defaultDelimiterChars('★') });
// { fires: true, replacement: 'o', backspaceCount: 1 }
```

## Données

<!-- translates: 084ce68142fa -->

Aucune n’est écrite à la main. Le dossier `_generated/web/` contient les projections que lit le
navigateur à la place des fichiers TOML et Lua et des scripts classiques que lisent les pilotes :

- `keyboard_data.js` (`tools/build/gen-keyboard-web-rules.cjs`) : le catalogue des délimiteurs
  (`Terminators.spec.js`), les valeurs par défaut et les types de pointeur de CapsWord
  (`manifest.toml`) et la déclaration du délai (`value_schema.json`). S’y ajoutent les listes de
  touches (`caps_word_auto_off.lua`) et les familles de la touche magique (`magic_key.json`).
- `text_rules.js` (même générateur) : `isWordChar` et `layoutMagicChar` de l’analyseur
  (`shortcut_typing.js`), dont le code source est repris mot pour mot.
- `nav_layers.js` (`tools/build/gen-keyboard-web-layers.cjs`) : `layers.recommended.toml`, résolu
  pour chaque système par `keymap-layers.cjs`, avec le groupe et la clé de libellé de chaque action.

## Tests

<!-- translates: bbe775c06ce0 -->

```sh
npm test --workspace @ergopti/keyboard-web
node tools/test/test-keyboard-web-corpora.cjs
node tools/test/test-keyboard-web-generated.cjs
```

`tests/web/unit/` vérifie les sessions (CapsWord, nombre de répétitions de la couche, règle de
répétition) avec le paquet seul, sous Node, sur n’importe quel système. Les deux contrôles de
`tools/test/` rejouent les corpus communs : `caps_word/auto_off_vectors.json`,
`hotstrings/repeat_key_vectors.json`, `hotstrings/magic_key_vectors.json` et les vecteurs du
fichier recommandé dans `keymap_layers/vectors.json`. Ils vérifient aussi que chaque fichier
généré correspond à son générateur et à ses sources.

## Ce que le navigateur ne peut pas faire

<!-- translates: a86565e27379 -->

| Fonctionnalité                                                                                                                                                                                | Raison                                                                                                                      | Ce que montre une simulation fidèle                                                                                                                     |
| --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Les actions de couche des groupes `window`, `media` et `system` (agrandir, ancrer ou changer d’écran une fenêtre, volume, coupure du son, luminosité, Spotlight) et tous les `call:<handler>` | Ce sont des raccourcis du système et des fonctions natives ; une page ne peut ni déplacer une fenêtre ni changer le volume. | Une notification avec le `labelKey` de l’action (`sg_actions.<id>` ou `layer_actions.<id>`), et `canonical` pour la combinaison qu’enverrait le pilote. |
| Les frappes brutes hors de l’édition de texte (F2, F12, touches F de macOS, passage d’une fenêtre à l’autre avec Tab)                                                                         | Elles appartiennent à l’application active ou au système.                                                                   | Une notification qui nomme la combinaison tirée de `canonical`.                                                                                         |
| Le déplacement et la duplication de lignes (`move_line_up`, `duplicate_line_down`)                                                                                                            | Ce sont des raccourcis d’éditeur ; un simple champ de texte n’en a pas.                                                     | La page peut appliquer l’identifiant de l’action à son modèle de texte, ou sinon l’annoncer.                                                            |
| Les touches de couche placées sur la molette et les boutons de la souris                                                                                                                      | Le navigateur ne peut pas s’emparer de la souris pendant l’appui long, comme le fait le hook Linux.                         | Rien : elles ne sont pas associées dans l’émulateur.                                                                                                    |
| Le verrouillage de Verr. Maj par CapsWord                                                                                                                                                     | Les pilotes verrouillent le Verr. Maj du système ; une page ne le peut pas.                                                 | `active` indique à la page de taper avec le niveau Verr. Maj de la disposition, ou avec `capsWordText()`.                                               |

## Comment ajouter…

<!-- translates: 464eae0406a8 -->

- **Un délimiteur, une valeur par défaut de CapsWord ou une famille de la touche magique** :
  modifier la source commune (`Terminators.spec.js`, `manifest.toml`, `magic_key.json`), puis
  lancer `node tools/build/gen-keyboard-web-rules.cjs`.
- **Une touche ou une action de couche** : modifier `layers.recommended.toml` ou
  `layer_actions.toml`, puis lancer `node tools/build/gen-keyboard-web-layers.cjs`.
- **Une touche ou un événement de pointeur du navigateur** : compléter `BROWSER_KEY_NAMES` ou les
  tables de pointeur dans `src/web/caps_word.js`. Le module refuse de se charger quand il manque à ses
  tables un type déclaré ou une touche de la liste.
