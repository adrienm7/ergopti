<!-- packages/layout/layouts/README.fr.md -->

# @ergopti/layouts

<!-- translates: cbeb863d38fa -->

Pour taper avec les dispositions de clavier Ergopti, bépo et Ergo-L dans une page web ou dans Node, touches mortes comprises, quelle que soit la disposition de l’ordinateur.

## Licences

<!-- translates: 1567ea8e9bff -->

Le code et les quatre dispositions Ergopti sont sous licence MIT. Deux dispositions sont l’œuvre d’autres
personnes : leurs fichiers `.keylayout` sont repris tels quels, et chacune est accompagnée de sa licence dans le
paquet. Les `sources/` du bépo le décrivent dans le format propre à Ergopti, sous la licence du bépo.

| Disposition                 | Auteur             | Licence                                     | Notice                               |
| --------------------------- | ------------------ | ------------------------------------------- | ------------------------------------ |
| [bépo](https://bepo.fr)     | La communauté bépo | [CC BY-SA 3.0](catalog/common/bepo/LICENSE) | [NOTICE](catalog/common/bepo/NOTICE) |
| [Ergo-L](https://ergol.org) | Léo Cazenave       | [WTFPL 2](catalog/common/ergol/LICENSE)     | –                                    |

## Rôle

<!-- translates: 89466e8c6889 -->

Ce paquet contient les données des dispositions et leur adaptateur web. Les applications Windows, macOS et
Linux téléchargent leur catalogue de dispositions depuis `catalog/common/`, et le site sert les exports KLA de
`catalog/platforms/web/`. Avec `src/web/`, on tape dans le navigateur avec une disposition du registre. C’est
le portage de l’émulation keylayout des pilotes
(`packages/layout/layouts/src/common/engine/composer/keylayout_emulation.lua`, le moteur de macOS et de Linux, et son jumeau
AutoHotkey pour Windows). Le corpus de frappes partagé garantit qu’il se comporte comme eux. Lire et valider
le format source d’Ergopti est le travail de `@ergopti/format` ; transformer une disposition en fichiers
`.keylayout`, XKB, KLC ou DLL, celui de `@ergopti/generator`.

## API publique

<!-- translates: a37ea79fe45f -->

Le point d’entrée du code est `src/web/index.js` (`@ergopti/layouts`), de simples modules ES qui n’accèdent ni au
DOM ni à l’horloge :

```js
import {
	CATALOGUE,
	catalogueEntry,
	compileLayout,
	createTypist,
	TYPE,
	TYPE_PASS,
	SHORTCUT
} from '@ergopti/layouts';

const entry = catalogueEntry('ergopti_plus'); // any id of CATALOGUE: ergopti, ergopti_plus, bepo, ergol…
const text = await (await fetch(`/layouts/registry/${entry.file}`)).text();
const typist = createTypist(compileLayout(text, entry.keycode_convention), {
	number_row: 'native', // any [layout] setting; the manifest defaults fill the rest
	layout: { emulate_top_row: true }
});

input.addEventListener('keydown', (event) => {
	const held = {
		shift: event.shiftKey,
		caps: event.getModifierState('CapsLock'),
		option: event.getModifierState('AltGraph'),
		ctrl: event.ctrlKey,
		alt: event.altKey && !event.getModifierState('AltGraph'),
		win: event.metaKey
	};
	const { decision, text } = typist.press(
		event.code,
		held,
		event.key.length === 1 ? event.key : undefined
	);
	if (decision === TYPE || decision === TYPE_PASS) insert(text); // TYPE_PASS: then let the key act
	if (decision === TYPE) event.preventDefault();
	// SHORTCUT: `text` is the character the chord sends (Ctrl+C on the key typing c)
});
```

- `CATALOGUE` : les dispositions du registre (`id`, `name`, `family`, `version`, `file`, `keycode_convention`,
  `geometry`, `languages`, `variants`), générées à partir de `catalog/common/index.json`. `catalogueEntry(id)`
  lève une erreur si l’identifiant est inconnu.
- `compileLayout(text, convention, { composer })` : lit le `.keylayout` avec la fonction `readKeylayout` de
  `@ergopti/keyviz` (une seule analyse pour le dessin et la frappe) et le compile. Une action ou un enchaînement
  défectueux lève une erreur ici, jamais au moment d’une frappe.
- `createTypist(model, settings)` : `press(code, held, native)` renvoie `{decision, text}`, où `decision` prend
  l’une de ces valeurs :
  - `PASS` : la touche n’appartient pas à la disposition, comme Retour arrière ou les flèches, et le navigateur s’en
    occupe ;
  - `TYPE` : insérer `text`, qui vaut `''` tant qu’une touche morte est en attente ;
  - `TYPE_PASS` : insérer `text`, puis laisser la touche agir ;
  - `SHORTCUT` : un raccourci avec Ctrl, Alt ou Win, dont `text` est le caractère envoyé.

  S’y ajoutent `legend(code)`, `pending()`, `pendingText()` (le caractère propre à la touche morte en attente),
  `reset()`, `flush()` et `configure(settings)`. Enfin, `numberRow` donne l’ordre en vigueur sur la rangée des
  chiffres et l’identifiant de la raison d’un refus.

- `layoutSettings(overrides)` et `LAYOUT_DEFAULTS` : les réglages de `[layout]` (`base`, `alt_gr`, `number_row`,
  `edges`, `layout.emulate_<row>`, `accented`), avec les valeurs par défaut du manifeste des fonctionnalités.
- `emulation` : les étapes elles-mêmes (`compile`, `decide`, `step`, `resolve`, `keyMapIndex`, `numberRowSwaps`,
  `accentedChoices`…), nommées comme dans le module Lua.

Ergopti+ est la disposition `ergopti_plus` du registre (ses touches mortes supplémentaires et la touche magique ★
sont dans son `.keylayout`) ; les variantes ANSI sont `ergopti_ansi` et `ergopti_plus_ansi`.

Le point d’entrée des données est `catalog/common/index.json`, le catalogue généré : une entrée par disposition,
avec son fichier, sa somme de contrôle, sa taille, sa licence et ses métadonnées. Les dossiers qu’il nomme font
eux aussi partie de l’API : `<id>/<id>.keylayout`, `<id>/meta.toml`, `<id>/manifest.toml` et les fichiers
d’extension. Les applications installées lisent ce dossier sur raw.githubusercontent.com, au chemin que donne leur
`registry.folder`. Le déplacer couperait donc du catalogue toutes les applications publiées avant ce changement
(le mainteneur a supprimé les copies aux anciens chemins le 2026-12-20). Le site le sert aussi, à l’adresse
`/layouts/registry/`.

## Données

<!-- translates: c1b98d9e0cba -->

- `catalog/common/<id>/` : un dossier par disposition du registre, décrit dans `catalog/common/README.md`.
  `<id>/sources/*.toml` est la disposition dans le format source d’Ergopti
  (`packages/layout/format/schema/layout-source-format.md`).
- `catalog/common/index.json` : généré à partir de tous les `meta.toml` par `npm run build:layouts-index`. À ne
  pas modifier.
- `catalog/platforms/web/kla_iso/` et `catalog/platforms/web/kla_ergodox/` : chaque version d’Ergopti exportée
  pour Keyboard Layout Analyzer, servie par le site sous `/layouts/`.
- `catalog/platforms/macos/bundles/` : les bundles de dispositions publiés pour macOS (écrits par
  `tools/build/generate_macos_keylayouts.py`, un `Ergopti_vX.Y.Z.bundle` par version, compressé dans
  `zipped_bundles/`). La construction de l’application macOS embarque le plus récent, et le générateur XKB pour
  Linux les convertit.
- `catalog/platforms/macos/archive/` : les fichiers .keylayout figés des anciennes versions d’Ergopti, que le site
  dessine.
- `catalog/platforms/windows/` : les programmes d’installation (`.exe`) et les sources (`.kbe`) KbdEdit de chaque
  version publiée d’Ergopti. La construction de l’application Windows publie le plus récent.

[docs/history/layout_drafts/](docs/history/layout_drafts/README.md) contient les brouillons Optimot et Optim7
qui ont mené à Ergopti, que le site dessine étape par étape.

[docs/research/](docs/research/README.md) explique, sources à l’appui, pourquoi chaque disposition a été conçue
ainsi.

Le site continue de servir ces trois dossiers à leurs anciennes URL, `/ergopti/macos/bundles/`,
`/ergopti/macos/0_old/` et `/ergopti/windows/`, grâce à des entrées de la table publique de `manifest/paths.json`.

- `_generated/reference/azerty.keylayout` : l’AZERTY français, que le site dessine à côté d’Ergopti. Ce fichier est généré à partir de la table de référence de l’éditeur de dispositions par `npm run codegen:reference-keylayouts`. Il ne figure pas dans le registre, car les applications ne le proposent pas. À ne pas modifier.
- `_generated/web/emulation_data.js` : la table des codes de touches de macOS, les rangées de touches physiques,
  les valeurs par défaut de `[layout]` et le catalogue que lit l’adaptateur web. Ce fichier est généré à partir de
  `packages/layout/layouts/src/common/data/`, du manifeste des fonctionnalités et de `catalog/common/index.json` par
  `node tools/build/gen-layouts-web-emulation-data.cjs` (`npm run gen`). À ne pas modifier.

## Ce que le navigateur ne peut pas faire

<!-- translates: 71ac78211189 -->

- Installer ou sélectionner une disposition du système : la page émule la disposition par-dessus celle du visiteur,
  comme le fait l’émulation des pilotes. Elle affiche le nom de la disposition et précise que rien n’est installé.
- Exécuter un raccourci : une décision `SHORTCUT` donne le caractère qu’envoie Ctrl, Alt ou Win (Ctrl+C sur la
  touche qui tape c). Le raccourci lui-même appartient cependant au navigateur et au système. Une simulation fidèle
  montre la combinaison (`Ctrl + c`) et son sens habituel au lieu de l’exécuter ; Cmd/Win/Ctrl + Espace restent ceux
  du système.
- Reconnaître AltGr sur macOS et sur certains claviers : le navigateur signale Option ou la paire Ctrl+Alt. La page
  les fait correspondre elle-même à `option` et devrait proposer à l’écran un AltGr qui reste enclenché (comme les
  modificateurs de keyviz) aux visiteurs qui n’en ont pas.
- Savoir d’avance ce que tape la disposition du visiteur sur une touche que l’émulation laisse au système
  (l’argument `native`) : seul `KeyboardEvent.key` le dit.

## Tests

<!-- translates: 0048063c85a8 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm test --workspace @ergopti/layouts
```

`tests/web/unit/` rejoue le corpus de frappes des pilotes à travers l’adaptateur web, pour que le site tape ce que
tapent tous les pilotes. Ce corpus (`common/tests/corpus/layouts/keylayout_vectors.json` et
`emulation_vectors.json`) est aussi rejoué par le contrat Lua sur macOS et Linux et par l’émulation Windows. Les
tests de `tests/common/unit/` vérifient que le catalogue nomme exactement les dossiers de dispositions et que chaque
dossier contient son `.keylayout` et son `meta.toml`. Toutes les sources et tous les exports KLA doivent aussi se
lire sans erreur. Les contrôles du dépôt sur les dispositions vont plus loin, comme
`node tools/test/test-layout-sources.cjs` : une source reproduit son `.keylayout`, et les pilotes tapent ce que dit la
disposition. Aucun de ces tests ne demande d’installer quoi que ce soit de propre à une
plateforme.

## Comment ajouter…

<!-- translates: 086b605cef2e -->

- Pour ajouter une disposition : créer `catalog/common/<id>/` avec `<id>.keylayout`, `meta.toml` et `manifest.toml`
  (en copiant `ergol/`), puis lancer `npm run build:layouts-index`.
- Pour ajouter une disposition dont la licence interdit l’usage commercial : procéder de même, avec
  `distribution = "download"` dans son `meta.toml`. L’application la propose alors dans la liste et la télécharge à
  la demande, après avoir montré son auteur et sa licence. Ni les programmes d’installation ni ce paquet ne la
  contiennent. Une telle disposition est accompagnée de sa `LICENSE` et de sa `NOTICE`, et
  `tools/build/check_layout_extension_payload.py` refuse une application compilée qui la contient.
- Pour modifier la source d’une disposition : éditer `catalog/common/<id>/sources/<id>.toml`, puis reconstruire le
  `.keylayout` avec `node tools/layout-source.cjs`.
- Pour publier un export KLA : ajouter le fichier JSON à `catalog/platforms/web/kla_iso/` ou à
  `catalog/platforms/web/kla_ergodox/`.
