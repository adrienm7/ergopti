<!-- packages/features/widgets/README.fr.md -->

# @ergopti/widgets

<!-- translates: d32e8c3b402b -->

Les widgets du bureau : ce que chacun montre, son dessin, sa place, leur page et
leur menu, écrits une seule fois pour les trois ordinateurs.

## Rôle

<!-- translates: 43e0682c7e8c -->

Un widget est un petit dessin qui reste sur le bureau. Certains montrent des
chiffres des statistiques de frappe, d’autres n’en ont pas besoin, comme les lettres
de la disposition active : les statistiques sont une source parmi d’autres. Ce
paquet décide quels widgets existent, ce qui est lu pour eux et quand, leur dessin,
leur place, et ce que font leurs réglages et leur menu. Un système ne donne que ses
fenêtres, ses écrans et ses sources.

Sans widget, le coût est d’une lecture du fichier qui les garde : ni fenêtre, ni
minuterie, ni moteur avant qu’un widget existe ou que leur page s’ouvre. Un widget
sans statistiques ne les demande jamais et ne les charge jamais.

Les widgets sont gardés dans leur propre fichier, avec ce qui appartient à l’ordinateur. Leur
place ne veut rien dire sur un autre : ils ne sont donc pas dans les réglages. La sauvegarde de
la configuration les contient, et une réinitialisation les retire.

Les applications chargent ces fichiers depuis leur dossier `widgets/` : chacun y est
une copie générée de ce paquet (`mounts` de manifest/paths.json). Modifier les
fichiers d’ici, jamais une copie ; `npm run gen` et le contrôle fait avant chaque
commit la réécrivent.

## Interface publique

<!-- translates: efa9109e5c85 -->

- `src/common/widget_desk.lua` (macOS et Linux) et
  `src/windows/engine/widget_desk.ahk` : le bureau qui tient les widgets. Une
  application lui donne les ports que liste `[desk]` de `widgets.toml` ; un port
  oublié est refusé au démarrage.
- `src/common/widget_service.lua` : démarre ce bureau au premier widget, et
  `widget_menu.lua` contient ce que font les lignes du menu.
- `src/<système>/adapters/widget_surface` : une fenêtre sans cadre, sous les autres ou
  au-dessus, qui ne prend jamais le clavier.
- `src/<système>/ui/` : la part de chaque application pour le bureau, la page et le menu.

## Le moteur et sa copie en AutoHotkey

<!-- translates: dd7ee7a0673b -->

Les autres fichiers de `src/common/` sont écrits dans une petite partie de Lua que
`tools/codegen/widgets/codegen-widgets.cjs` traduit en AutoHotkey, dans
`_generated/`. `widget_host` est le seul écrit deux fois. Les trois systèmes rejouent
les mêmes cas, `tests/common/unit/widget_vectors.json` et `widget_desk_vectors.json`.

## Données

<!-- translates: 95b03487d711 -->

`catalog/common/widgets.toml` liste les widgets, leurs tailles, leurs périodes, leurs
objectifs et leurs couleurs, les programmes connus pour partager l’écran, et l’espace
entre deux widgets.

## Tests

<!-- translates: 6261204239fd -->

`tests/<système>/unit/` rejoue les cas et fait vivre le bureau avec de fausses
fenêtres, dans les tests de chaque application. `npm run test:ui-pages-behaviour`
essaie la page.

## Comment ajouter…

<!-- translates: 993d2f087321 -->

- Un widget : un `[[widget]]` dans `widgets.toml`, avec son thème, son dessin et ce qui
  est lu pour lui. Puis son nom dans les textes de la page, et ses cas dans
  `widget_vectors.json`. Chaque système l’a dès que `npm run gen` a tourné.
- Un dessin : une fonction de `src/common/widget_charts.lua` ou d’un fichier voisin,
  appelée par `widget_drawing.lua`.
- Un réglage : un champ de `widget_board.lua`, ses choix dans `widget_choices.lua`,
  puis sa ligne dans la page.
