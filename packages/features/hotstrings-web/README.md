<!-- packages/features/hotstrings-web/README.md -->

# @ergopti/hotstrings-web

Text expansion for the browser: type a short trigger and get its long text, with smart casing, Backspace undo and TOML files. No dependency.

A hotstring is a short text that becomes a longer one as you type: `btw` and a
space give `by the way`. This package brings to any web text field what
AutoHotkey, Espanso or TextExpander do on a desktop. It takes the text before
the caret and the key just typed, and says what to replace; it never touches
the page itself, so it works with a textarea, CodeMirror or your own editor.

```sh
npm install @ergopti/hotstrings-web
```

<!-- example -->

```js
import { HotstringMatcher, expandOutput, parseHotstrings } from '@ergopti/hotstrings-web';

const { hotstrings } = parseHotstrings(`
format = "ergopti-hotstrings/2"

[[hotstring]]
trigger = "btw"
output = "by the way"
`);
const matcher = new HotstringMatcher(hotstrings);

// Type a sentence, one character at a time.
let text = '';
for (const char of 'So btw, hello. BTW!') {
	const expansion = matcher.match(text, char);
	if (expansion) {
		text = text.slice(0, text.length - expansion.deleteCount) + expandOutput(expansion.insert).text;
		if (expansion.consumedKey) continue;
	}
	text += char;
}
console.log(text);
```

It prints:

```text
So by the way, hello. BY THE WAY!
```

- The case follows what was typed: `BTW` gives `BY THE WAY`.
- `ExpansionUndo` gives the typed text back when Backspace follows an expansion.
- `TypographyEngine` types curly quotes, apostrophes, dashes and no-break spaces.
- An optional [Svelte 5](https://svelte.dev) component edits a list of hotstrings:
  `@ergopti/hotstrings-web/HotstringEditor.svelte`.

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says
how. The engine comes from [Ergopti](https://github.com/adrienm7/ergopti), whose
desktop app expands the same hotstrings in every application on Windows, macOS
and Linux: [ergopti.fr](https://ergopti.fr). Try it in your browser in the
[playground](https://ergopti.fr/playground). Its tests replay the desktop
engines' own cases.

## Purpose

The browser's hotstring engine: it matches typed text against hotstrings,
expands their output, undoes an expansion with Backspace, reads and writes
the TOML hotstring files, and offers a Svelte editor for them. The site uses it
to emulate hotstrings. The desktop engines live in
[`@ergopti/hotstrings`](../hotstrings/README.md) and the shipped hotstrings in its
catalogue; the tests replay their shared corpus
(`apps/ergoptia/src/_shared/tests/corpus/hotstrings/`).

## Public API

The public entry is `src/web/index.ts`, plus the editor at
`src/web/HotstringEditor.svelte`; npm receives both compiled in `dist/`, with
their types. Nothing else of the package may be imported
from outside it.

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
  reads v2 and Ergopti's v1 personal format; `serializeHotstrings(list): string` writes v2.
- `new HotstringMatcher(list, options?)`, `match(before, typed): Expansion | null` where
  `Expansion = { hotstring, deleteCount, insert, consumedKey, restore }`, and `applied(before)`.
- `expandOutput(output, { date?, selection?, values? }): { text; cursor }`.
- `new ExpansionUndo(windowMs = 500)`, `record({ trigger, insert, at })`, `backspace(now)`, `clear()`.
- `HotstringEditor.svelte` (entry `@ergopti/hotstrings-web/HotstringEditor.svelte`): props
  `hotstrings` (bindable), `labels` (partial, English defaults in `DEFAULT_LABELS`), `onchange`.
  Its rules are exported as plain functions (`validateDraft`, `saveDraft`, `importToml`, ...).

### Semantics (Ergopti's contract)

- **When it fires.** `expand = "terminator"` (default) fires on a terminator typed after the
  trigger: Ergopti's defaults are space, Tab, Enter, `★`, `,` `;` `.` `!` `?` `:`.
  `immediate` fires on the trigger's own last character; `enter`, `tab`, `key` only on that key.
  The longest trigger wins, then the higher `priority`, then the first listed. When an immediate
  and a terminator trigger both fire, the terminator one wins when it is strictly longer, or at
  equal length on a higher priority.
- **The longer one wins.** With `ab` and `abc`, `ab` fires at once; typing `c` right after takes
  its text back and writes the one of `abc`. The matcher keeps the letters typed for this, as long
  as `before` reads what its last answer left: a Backspace, a click or an edit elsewhere ends it.
  When you insert another text than `insert` (a placeholder filled in), tell it with
  `applied(before)`.
- **Terminator.** `echo` (default) types it after the output, `consume` swallows it. The magic
  key `★` is always consumed. A no-break or narrow no-break space before `:` or `;` is tolerated.
  An echoed key with no character (a custom key such as `F2`) comes back with
  `consumedKey: false`, so the caller lets the key do its usual work.
- **Case.** By default the trigger fires typed in lower, Title or UPPER case and the output follows
  (`ppt` → `PowerPoint`, `Ppt` → `PowerPoint`, `PPT` → `POWERPOINT`); another casing fires nothing.
  `conform_case = false` folds the case and keeps the output verbatim (acronyms: `Adn` → `ADN`).
  `case_sensitive = true` fires only on the casing written. Placeholders are never re-cased.
- **Word start.** With `word_start = true` the character before the trigger must not be an ASCII
  letter, a digit, `_`, `@` or any non-ASCII character (the magic key included).
- An output equal to the typed trigger fires nothing.

### The Backspace rule

Within the window (500 ms by default, inclusive) after an expansion, a Backspace removes the
inserted text and gives back what was typed: the trigger as typed, casing included, without a
final magic key, then the terminator when it was echoed (`adn` + Space → `ADN ` → Backspace →
`adn `). A consumed terminator was never typed and does not come back (`btw★` → `btw`). Past the
window, after one undo, or after any other key (`clear()`), Backspace deletes only the output's
last character. This is `_shared/hotstrings/engine/backspace_restore.lua`.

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

Omitted fields take the defaults above; an unknown key or a wrong type is reported with its line
and the entry is skipped. A file without `format` is read as v1 (`personal_hotstrings.toml`):
`is_word` → `word_start`, `auto_expand` → `immediate`, `is_case_sensitive_strict` →
`case_sensitive`, `is_case_sensitive` alone → `conform_case = false`, the section → a tag;
`final_result` (cascades) is not kept.

### Placeholders

`{cursor}` (caret position, removed), `{selection}`, `{date}` (yyyy-mm-dd), `{date:DD/MM/YYYY}`
(tokens YYYY, MM, DD), `{value:NAME}` from `values`, `{{` and `}}` for literal braces. Anything
else, such as Typst `#mention("id")[Name]`, is plain text.

## Data

None. The tests read Ergopti's shared hotstring vectors and its demo
extension from the repository through `manifest/paths.json`
(`tests/web/unit/repository_root.ts`).

## Tests

Run the module's tests from the repository root:

```sh
npm --prefix packages/features/hotstrings-web ci
npm --prefix packages/features/hotstrings-web run coverage   # vitest, 100 % thresholds
npm run test:hotstrings-web                          # from the repository root
```

`tests/web/unit/` holds the unit and component tests (vitest with jsdom),
which need only Node on every platform; `npm run mutation` runs Stryker,
which must kill every mutant.

## How to add…

- A hotstring option: add it to `Hotstring` in `src/web/types.ts`, read and
  write it in `src/web/toml.ts`, honour it in `src/web/matcher.ts`, and pin it
  with a case in `tests/web/unit/`.
- A placeholder: handle it in `src/web/placeholders.ts` and test it in
  `tests/web/unit/placeholders.test.ts`.
- A shared contract case: add it to the drivers' shared hotstring vectors
  (the folder named at the top of this README), which
  `tests/web/unit/vectors.test.ts` replays.

MIT, see the repository's [LICENSE](../../../LICENSE).
