<!-- packages/features/hotstrings-web/README.fr.md -->

# @ergopti/hotstrings-web

<!-- translates: 77fa62dcf4b6 -->

Des abréviations dans le navigateur : quelques lettres tapées deviennent un long texte, avec adaptation de la casse, annulation par Retour arrière et fichiers TOML. Sans aucune dépendance.

## Rôle

<!-- translates: dd3f4e9d315d -->

C’est le moteur de hotstrings du navigateur : il reconnaît les abréviations dans le texte tapé,
les développe et annule un développement avec Retour arrière. Il sait aussi lire et écrire les
fichiers TOML de hotstrings, et propose un éditeur Svelte pour les modifier. Le site s’en sert
pour émuler les hotstrings. Les moteurs des applications de bureau se trouvent dans
[`@ergopti/hotstrings`](../hotstrings/README.md), et les hotstrings livrés, dans son catalogue ;
les tests rejouent leur corpus commun (`apps/ergoptia/src/_shared/tests/corpus/hotstrings/`).

## API publique

<!-- translates: 129f03f02c53 -->

Le point d’entrée public est `src/web/index.ts`, auquel s’ajoute l’éditeur,
`src/web/HotstringEditor.svelte` ; npm reçoit les deux compilés dans `dist/`, avec leurs types.
Rien d’autre ne doit être importé depuis l’extérieur du paquet.

```ts
import {
	HotstringMatcher,
	ExpansionUndo,
	expandOutput,
	parseHotstrings,
	serializeHotstrings
} from '@ergopti/hotstrings-web';

const { hotstrings, errors } = parseHotstrings(tomlText);
const matcher = new HotstringMatcher(hotstrings); // options: { terminators, consumed, magicKey }
const undo = new ExpansionUndo(500);

// On each key: `before` is the line's text before the caret.
const e = matcher.match(before, key); // key: a character, 'Enter', 'Tab' or a key name
if (e) {
	const { text, cursor } = expandOutput(e.insert, { selection, values: { title: 'My Book' } });
	// remove e.deleteCount UTF-16 units before the caret, insert `text`,
	// do not insert the key when e.consumedKey is true
	undo.record({ trigger: e.restore, insert: text, at: performance.now() });
} else if (key === 'Backspace') {
	const edit = undo.backspace(performance.now()); // null: delete one character as usual
} else {
	undo.clear();
}
```

- `parseHotstrings(text): { version: 1 | 2; hotstrings: Hotstring[]; errors: { line; message }[] }`
  lit le format v2 et le format personnel v1 d’Ergopti ; `serializeHotstrings(list): string` écrit
  du v2.
- `new HotstringMatcher(list, options?)`, `match(before, typed): Expansion | null`, où
  `Expansion = { hotstring, deleteCount, insert, consumedKey, restore }`, et `applied(before)`.
- `expandOutput(output, { date?, selection?, values? }): { text; cursor }`.
- `new ExpansionUndo(windowMs = 500)`, `record({ trigger, insert, at })`, `backspace(now)`, `clear()`.
- `HotstringEditor.svelte` (point d’entrée `@ergopti/hotstrings-web/HotstringEditor.svelte`) a pour
  props `hotstrings` (bindable), `labels` (partiel, avec les valeurs anglaises par défaut de
  `DEFAULT_LABELS`) et `onchange`. Ses règles sont exportées sous forme de simples fonctions
  (`validateDraft`, `saveDraft`, `importToml`, …).

### Sémantique (le contrat d’Ergopti)

- **Le déclenchement.** Avec `expand = "terminator"` (par défaut), il a lieu sur un caractère de
  fin tapé après l’abréviation. Ceux d’Ergopti sont par défaut l’espace, Tab, Entrée, `★`, `,` `;`
  `.` `!` `?` `:`. Avec `immediate`, il a lieu sur le dernier caractère de l’abréviation elle-même ;
  avec `enter`, `tab` et `key`, seulement sur cette touche. L’abréviation la plus longue l’emporte,
  puis la `priority` la plus haute, puis la première de la liste. Une abréviation immédiate et une
  abréviation à caractère de fin peuvent se déclencher en même temps. La seconde l’emporte alors
  si elle est strictement plus longue ou, à longueur égale, si sa priorité est plus haute.
- **La plus longue l’emporte.** Avec `ab` et `abc`, `ab` se développe tout de suite. Si `c` est tapé
  juste après, son texte est repris et remplacé par celui de `abc`. Pour cela, le moteur garde les
  lettres tapées tant que `before` est le texte laissé par sa dernière réponse. Un retour arrière,
  un clic ou une modification ailleurs y met fin. Un texte inséré différent de `insert` (une
  variable remplie) se signale avec `applied(before)`.
- **Le caractère de fin.** `echo` (par défaut) le tape après le texte développé, `consume` l’absorbe.
  La touche magique `★` est toujours absorbée. Une espace insécable, fine ou non, est tolérée avant
  `:` ou `;`. Une touche en `echo` qui n’a pas de caractère (une touche choisie, comme `F2`) revient
  avec `consumedKey: false`, pour que l’appelant lui laisse faire son travail habituel.
- **La casse.** Par défaut, l’abréviation se déclenche en minuscules, avec une majuscule initiale
  ou tout en majuscules, et le texte développé suit (`ppt` → `PowerPoint`, `Ppt` → `PowerPoint`,
  `PPT` → `POWERPOINT`). Une autre casse ne déclenche rien. Avec `conform_case = false`, la casse
  est ignorée et le texte développé reste tel quel (pour les sigles : `Adn` → `ADN`). Avec
  `case_sensitive = true`, seule la casse écrite est acceptée. La casse des variables n’est jamais
  modifiée.
- **Le début de mot.** Avec `word_start = true`, le caractère qui précède l’abréviation ne doit être
  ni une lettre ASCII, ni un chiffre, ni `_`, ni `@`, ni un caractère non ASCII (touche magique
  comprise).
- Un texte développé identique à l’abréviation tapée ne déclenche rien.

### La règle du Retour arrière

Pendant un court délai après un développement (500 ms par défaut, bornes comprises), Retour
arrière enlève le texte inséré et rend ce qui avait été tapé. L’abréviation revient telle quelle,
avec sa casse mais sans la touche magique finale, suivie du caractère de fin s’il avait été écrit
(`adn` + Espace → `ADN ` → Retour arrière → `adn `). Un caractère de fin absorbé n’a jamais été
écrit et ne revient pas (`btw★` → `btw`). Une fois le délai passé, après une première annulation
ou après toute autre touche (`clear()`), Retour arrière n’efface que le dernier caractère du texte
développé. C’est la règle de `_shared/hotstrings/engine/backspace_restore.lua`.

### TOML v2

```toml
format = "ergopti-hotstrings/2"

[[hotstring]]
trigger = "btw"
output = "by the way"
expand = "terminator"     # terminator | immediate | enter | tab | key
terminator = "echo"       # echo | consume
case_sensitive = false
word_start = true
tags = ["common"]

[[hotstring]]
trigger = "sig"
output = "Best regards,\n{cursor}"
expand = "key"
key = "F2"
terminator = "consume"
case_sensitive = false
conform_case = false      # optional, default true
word_start = false
priority = 50             # optional
description = "Mail signature"
```

Un champ omis prend la valeur par défaut donnée plus haut ; une clé inconnue ou un mauvais type est
signalé avec sa ligne, et l’entrée est ignorée. Un fichier sans `format` est lu comme du v1
(`personal_hotstrings.toml`) : `is_word` → `word_start`, `auto_expand` → `immediate`,
`is_case_sensitive_strict` → `case_sensitive`, `is_case_sensitive` seul → `conform_case = false`, la
section → une étiquette ; `final_result` (les cascades) n’est pas conservé.

### Variables

`{cursor}` (la position du curseur, retirée du texte), `{selection}`, `{date}` (yyyy-mm-dd),
`{date:DD/MM/YYYY}` (avec les éléments YYYY, MM et DD), `{value:NAME}`, lu dans `values`. Pour de
vraies accolades, il faut écrire `{{` et `}}`. Tout le reste, comme `#mention("id")[Name]` en
Typst, est du simple texte.

## Données

<!-- translates: 4b488cec209b -->

Aucune. Les tests lisent les vecteurs de hotstrings communs d’Ergopti et son extension de
démonstration dans le dépôt, en passant par `manifest/paths.json`
(`tests/web/unit/repository_root.ts`).

## Tests

<!-- translates: dba9d3c53a01 -->

Les tests du module se lancent depuis la racine du dépôt :

```sh
npm --prefix packages/features/hotstrings-web ci
npm --prefix packages/features/hotstrings-web run coverage   # vitest, 100 % thresholds
npm run test:hotstrings-web                          # from the repository root
```

`tests/web/unit/` contient les tests unitaires et ceux du composant (vitest avec jsdom), qui n’ont
besoin que de Node sur tous les systèmes. La commande `npm run mutation` lance Stryker, qui doit
tuer tous les mutants.

## Comment ajouter…

<!-- translates: 7cda5d17f0dc -->

- Une option de hotstring : l’ajouter à `Hotstring` dans `src/web/types.ts`, la lire et l’écrire dans
  `src/web/toml.ts`, l’appliquer dans `src/web/matcher.ts` et la fixer par un cas dans
  `tests/web/unit/`.
- Une variable : la traiter dans `src/web/placeholders.ts` et la tester dans
  `tests/web/unit/placeholders.test.ts`.
- Un cas du contrat commun : l’ajouter aux vecteurs de hotstrings que partagent les pilotes (dans le
  dossier nommé au début de ce README), que rejoue `tests/web/unit/vectors.test.ts`.

Licence MIT, voir le fichier [LICENSE](../../../LICENSE) du dépôt.
