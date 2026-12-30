<!-- packages/layout/keyviz/README.fr.md -->

# @ergopti/keyviz

<!-- translates: faf2ed5df02f -->

Dessine n’importe quelle disposition de clavier au format .keylayout de macOS sur tous les claviers courants (ISO, ANSI, ErgoDox, Corne…), sous la forme d’un SVG accessible et interactif. Sans aucune dépendance.

## Rôle

<!-- translates: 9f38d7580f91 -->

C’est l’affichage de clavier que partagent le site, le Lab et les WebViews de l’application. Il ne prend en entrée
qu’un `.keylayout` et n’importe rien du dépôt. La lecture et l’écriture du format source d’Ergopti reviennent aux
modules de dispositions, et les noms Unicode des caractères à la page qui l’utilise.

- **En entrée, un `.keylayout`.** Tous les caractères viennent du fichier : ceux de chaque couche de modificateurs que
  définit son modifierMap (base, Maj, Option/AltGr, Verr. Maj…) et ceux de chaque touche morte, même quand on
  l’atteint par une autre touche morte.
- **Des géométries sous forme de données :** ISO, ANSI, ABNT, JIS, les ordinateurs portables ISO et ANSI et les claviers
  75 %. Du côté d’Apple, le Magic Keyboard compact, dont les MacBook reprennent la géométrie, et celui à pavé numérique.
  Les autres sont l’ErgoDox, le Moonlander, le TypeMatrix 2030, le Planck (4×12), le Preonic (5×12), le Corne (3×6+3) et
  le Lily58/Sofle (4×6+5). Les claviers à rangées décalées et l’ErgoDox suivent un plan publié, que leurs tests
  verrouillent ; `getGeometry(id, { functionRow: true })` ajoute la rangée d’Échap et des touches F. Le Kinesis Advantage
  et le clavier « ergo » d’Ergo-L en font aussi partie. Une géométrie contient des positions, des tailles, des formes
  (le L de la touche Entrée ISO), des rotations, des codes, des mains et des doigts, mais jamais de caractère.
- **Une étape de personnalisation** entre la disposition et le dessin. Elle sert à montrer une seule couche ou plusieurs,
  ou encore ce que donne une touche morte. Les caractères d’une touche peuvent être déplacés vers une autre position, et
  des touches recevoir une légende de fonction ou une paire tap-hold. Les légendes d’une autre couche, comme une couche
  de navigation, peuvent aussi être superposées.
- **Un rendu accessible :** chaque touche est un bouton, dont le nom énonce tous les caractères avec leur couche. Le
  clavier ne compte que pour un seul arrêt de tabulation, et les flèches servent à s’y déplacer. Entrée ou un clic sur une
  touche morte montre ce qu’elle produit. Sur un modificateur (Maj, AltGr, Verr. Maj, Ctrl, une touche de couche), ils
  le gardent enclenché, y compris en combinaison (Maj + AltGr). Échap revient en arrière. Les thèmes clair et sombre
  conservent un contraste de 7:1, les touches font au moins 44 pixels CSS de large, et un tableau présente les mêmes
  données.
- **Deux apparences** (`LOOKS`). Celle par défaut, `contrast`, garantit un contraste de 7:1 à toutes les légendes, sur
  des touches claires ou sombres. L’autre, `classic`, dessine les touches comme le premier site d’Ergopti. Les doigts y ont
  des teintes translucides qui suivent un arc-en-ciel, avec un bord saturé sous chaque touche et de fins caractères
  blancs. Le
  caractère de la première couche est centré, à une taille de 0,4 touche, et surmonté de celui de Maj quand il est
  différent. Les touches de fonction sont noires, et Win et Option sont écrits en toutes lettres. Ce texte blanc
  atteint lui aussi un contraste de 7:1. Le dessus des touches aux teintes les plus claires (cyan, olive, vert, et le
  bleu-vert par défaut) est assombri, juste assez pour y parvenir. La teinte et le bord ne changent pas.
- **Des touches lisibles :** le caractère d’une couche occupe la même place sur toutes les touches. La base est en bas à
  gauche, Maj en haut à gauche, AltGr en bas à droite et Maj + AltGr en haut à droite. Si deux couches donnent le même
  caractère, il n’apparaît qu’une fois. Les touches vides sont réduites à leur contour. Les touches mortes portent des
  rayures larges et douces à l’endroit de leur caractère mort, de leur propre couleur, un peu plus foncée. Les légendes
  restent droites sur les touches pivotées. Leur taille vient d’une échelle typographique unique, en unités de touche, et
  diminue jusqu’à ce que le texte tienne. Sous le clavier, une légende explique les places et les couleurs.
- **Une loupe :** survoler une touche ou lui donner le focus l’affiche en grand. Chaque caractère y est accompagné de sa
  couche, de son point de code et de son nom Unicode. Les noms viennent d’une fonction `characterName` que fournit la
  page, car le paquet ne contient aucune table de caractères.
- **Des outils facultatifs :** un sélecteur de couche, un sélecteur de géométrie et le téléchargement en SVG ou en PNG du
  clavier tel qu’il est dessiné.

## API publique

<!-- translates: 7dfb5c6817b3 -->

Le point d’entrée public est `src/web/index.js`, importé sous le nom `@ergopti/keyviz` ; la feuille de style est
`@ergopti/keyviz/keyviz.css`. Rien d’autre ne doit être importé depuis l’extérieur du paquet. Ce point d’entrée réexporte
tout le contenu de `src/common/index.js`, la partie indépendante du DOM. Celle-ci comprend la lecture, les géométries, le
modèle de vue, le rendu en SVG et en tableau, la légende et la loupe. S’y ajoutent le clavier interactif du navigateur (`mountKeyviz`,
`nearestKey`, `rowEdge`) et ses exports (`boardSvgText`, `boardPngBlob`, `fileStem`).

```js
import { parseKeylayout, getGeometry, mountKeyviz } from '@ergopti/keyviz';
import '@ergopti/keyviz/keyviz.css';

const text = await (await fetch('/layouts/my_layout.keylayout')).text();
// `iso` when the file numbers the key left of 1 as code 10, `ansi` (Apple's kVK names) otherwise.
const model = parseKeylayout(text, { convention: 'ansi' });

const keyboard = mountKeyviz(document.querySelector('#keyboard'), {
	model,
	geometry: getGeometry('iso'),
	options: { name: 'My layout' }
});

// Later: another layer alone, another board, or what the circumflex gives.
keyboard.update({ options: { single: 'option' } });
keyboard.update({ geometry: getGeometry('ergodox') });
keyboard.destroy();
```

Ce que montre un clavier tient dans un petit état, `{layer, deadKey}`. Le champ `layer` vaut `all` (toutes les couches),
`base`, une combinaison de modificateurs (`shift`, `option`, `shift_option`, `caps`, `command`…) ou `layer` (une couche
superposée). Le champ `deadKey` est la touche morte ouverte. Une page qui a ses propres commandes gère elle-même cet état : elle
passe `layerState` et `onLayerState`, et redessine le clavier quand celui-ci demande un autre état. Le clavier et les
commandes restent ainsi toujours d’accord.

```js
const keyboard = mountKeyviz(element, {
	model,
	geometry: getGeometry('iso'),
	layerState: { layer: 'all', deadKey: null },
	onLayerState: (next) => keyboard.update({ layerState: next, options: myOptionsFor(next) }),
	controls: { layers: true, geometries: ['iso', 'ergodox', 'typematrix_2030'] },
	exports: true,
	look: 'classic', // or 'contrast', the default
	colorLegend: 'fingers',
	characterName: (char) => myUnicodeNames.nameOf(char.codePointAt(0))
});
```

Une page met en valeur certaines touches avec `options.keys`, par identifiant de touche. La clé `classes` ajoute des classes,
et `style` contient des propriétés CSS personnalisées, comme une couleur de carte de chaleur que lit sa feuille de style. Les
textes `name` et `description` disent aux technologies d’assistance ce que la touche représente sur cette page. Un état
`pressed` fait de la touche un bouton à bascule. Un `badge` place jusqu’à trois caractères dans son coin ; comme il est
masqué aux technologies d’assistance, la page doit aussi le dire en mots. Une `action` indique ce que lance une touche, par
exemple `{ sign: '⇧⤒', words: 'Sel. start', name: 'Select to the start', corner: 'q' }`. Le signe est alors dessiné
au-dessus des mots, et le caractère habituel de la touche dans son coin. Les mots passent à la ligne à une taille lisible
et ne sont jamais comprimés ; un trait d’union conditionnel indique où en couper un. Le texte `held` ajoute une bande pleine, qui dit ce que fait la touche quand elle est maintenue. Un `tooltip` est ce qui s’affiche au
survol du pointeur ; une touche dessinée comme une figure n’en a pas. Un éditeur passe `onMove({from, to, copy})` pour que
l’on puisse faire glisser une touche sur une autre. Son `focusKey` désigne la touche qui porte l’arrêt de tabulation du
clavier. Avec `layerKeys: false`, c’est la page qui décide de l’effet de toutes les touches, y compris les touches mortes
et les modificateurs. Sans `onKey` ni `onMove`, un tel clavier explique la seule couche de son `layerState` : il la
garde, et aucune de ses touches n’est un bouton pour un lecteur d’écran :

```js
const keyboard = mountKeyviz(element, {
	model,
	geometry,
	focusKey: 'KeyE',
	options: {
		keys: { KeyE: { pressed: true, style: { '--heat': '40%' }, name: 'e, 12 %', badge: '1' } }
	},
	onKey: ({ key }) => select(key.id),
	onMove: ({ from, to, copy }) => (copy ? copyKey(from, to) : swapKeys(from, to))
});
```

Une page qui affiche un clavier à elle, sans rien monter, importe `@ergopti/keyviz/drawing`. Ce module contient le modèle
de vue, les moteurs de rendu et les déplacements entre touches. Les géométries fournies, le lecteur de `.keylayout` et le clavier interactif n’y sont pas, ni la légende des touches qui lancent une `action`. Il pèse environ un tiers de l’ensemble, pour un dessin identique.

Le clavier interactif dessine lui-même ces légendes. Une page qui produit des chaînes de caractères doit fournir la légende : `renderSvg(view, { actionLegend: renderActionLegend })`.

Sans `onLayerState`, le clavier garde l’état lui-même (`nextLayerState` et `layerStateOptions` sont exportées pour les
pages qui veulent suivre les mêmes règles).

Sans DOM (rendu côté serveur, pages statiques, tests), il suffit de construire le modèle de vue et d’en tirer des chaînes
de caractères :

```js
import { buildViewModel, renderSvg, renderTable } from '@ergopti/keyviz';

const view = buildViewModel(model, getGeometry('ansi'), {
	slots: ['base', 'shift', 'option', 'shift_option'],
	deadKey: null,
	remap: { KeyB: 'KeyN' }, // the B position shows what the N key types
	keys: { CapsLock: { tap: 'enter', hold: 'control' } },
	labels: { layers: { shift: 'Maj' } } // your words; English by default
});
const svg = renderSvg(view); // renderSvg(view, { look: 'classic' }) for the classic look
const shown = renderSvg(view, { keyRole: 'img' }); // a board that only shows: its keys are images, not buttons
const table = renderTable(view);
```

Le modèle (`parseKeylayout`) associe à chaque position `KeyboardEvent.code` du W3C la cellule que donne chaque couche. Une
cellule est de la forme `{kind: 'text', text}`, `{kind: 'control', text}` ou `{kind: 'dead', state, terminator}`. La table
`deadKeys[state].keys` contient les mêmes cellules, après cette touche morte. La fonction `readKeylayout` renvoie la forme
canonique de plus bas niveau (schéma 1), commune aux autres lecteurs d’Ergopti.

La page règle l’apparence du clavier avec les propriétés personnalisées de `keyviz.css` (`--keyviz-key-bg`,
`--keyviz-text`, `--keyviz-dead`…). L’attribut `data-theme="dark"` ou `"light"` se place sur la racine ou sur un ancêtre,
de même que `data-colors="fingers"`, qui colore les touches par doigt. L’apparence classique lit ses propres propriétés.
Les propriétés `--keyviz-classic-hue`, `-saturation`, `-lightness` et `-opacity` colorent le bord et le contour ; `-face-saturation` et
`-face-lightness`, le dessus de la touche, sous le texte. Pour teinter une touche, une page fixe sa teinte et son dessus,
comme le fait le site pour sa carte de chaleur des fréquences.

## Données

<!-- translates: 4f389339dab2 -->

Aucune. Les géométries sont du code, avec un appel de constructeur par clavier, dans `src/common/geometries/`. Elles
contiennent des positions, des tailles, des formes, des codes, des mains et des doigts, jamais de caractère. Les textes
affichés sont ceux de la page, qui les passe dans `labels` (en anglais par défaut).

## Tests

<!-- translates: 192efa4b84bd -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/keyviz
```

`tests/common/unit/` teste le code de `src/common/`, indépendant du DOM, avec les fichiers `.keylayout` de
`tests/common/unit/fixtures/` ; `tests/web/unit/` teste les règles du clavier interactif qui se passent du DOM. Les deux
s’exécutent avec Node sur toutes les plateformes, sans navigateur. Trois contrôles se trouvent en dehors du paquet. Le
premier, `tools/test/test-keyviz-boundary.cjs`, fait respecter la limite de ses imports. Le deuxième,
`tools/test/test-keyviz-keylayout-parity.cjs`, vérifie qu’il lit les dispositions livrées comme le fait l’outil de
composition web. Le troisième, `tools/test/test-keyboards-use-keyviz.cjs`, vérifie que tous les claviers affichés par
Ergopti sont dessinés par keyviz.

## Comment ajouter…

<!-- translates: b9bbe5713d84 -->

- Pour ajouter une géométrie : l’écrire avec les constructeurs de `build.js`, dans
  `src/common/geometries/staggered.js` (claviers à rangées décalées), `apple.js` ou `ergonomic.js` (claviers en deux
  parties et claviers orthogonaux). Il faut ensuite l’ajouter à `GEOMETRIES` dans `src/common/geometries/index.js`. Le test
  `tests/common/unit/geometry.test.js` vérifie son schéma. Un clavier à rangées décalées a aussi besoin de ses largeurs,
  tirées d’une source citée, dans `tests/common/unit/reference_widths.js` : ne jamais écrire une largeur de mémoire.
- Pour ajouter une légende de fonction (le symbole et le nom d’une touche) : l’ajouter à `LEGENDS` dans
  `src/common/legends.js`.
- Pour changer une couleur ou une taille du clavier : modifier les propriétés personnalisées de `src/web/keyviz.css`.
  Pour l’apparence classique, les tailles de texte sont dans `CLASSIC_TYPE_SCALE` (`src/common/render.js`), et les
  couleurs dans les règles `data-look='classic'` de `src/web/keyviz.css` (verrouillées par
  `tests/web/unit/classic_style.test.js`).

## Crédits

<!-- translates: 7b557c9e142a -->

Les géométries sont écrites à partir des dimensions publiques des claviers. Deux idées viennent de
[Kalamine](https://github.com/OneDeadKey/kalamine) et de [x-keyboard](https://github.com/OneDeadKey/x-keyboard) (MIT), de
Fabien Cazenave, qu’utilise le site d’Ergo-L. L’une est de dessiner une disposition sur des géométries interchangeables,
l’autre est la place donnée aux quatre niveaux sur la touche. Aucun code n’en a été copié. Le fichier de test `ergol.keylayout` est la
disposition Ergo-L de Léo Cazenave (WTFPL v2, voir `tests/common/unit/fixtures`).

## Licence

<!-- translates: 81a3e4a3908d -->

MIT, la licence du dépôt (fichier `LICENSE` à la racine du dépôt).
