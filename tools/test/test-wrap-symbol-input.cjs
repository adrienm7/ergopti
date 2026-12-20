// tools/test/test-wrap-symbol-input.cjs

/**
 * ==============================================================================
 * MODULE: Wrap Symbol Input Gate
 * DESCRIPTION:
 * Runs the live check of the macOS « add a wrap symbol » dialog, the
 * JavaScript for Automation script in macos/core/ui/engine/dialog_util.lua
 * (SYMBOL_PROMPT_JS), outside the dialog: its character count replays the
 * shared caret-step corpus, and its acceptance agrees with the rule the Lua
 * drivers apply (_shared/keyboard/engine/wrap_symbol_input.lua), with the
 * ranges that module hands it.
 *
 * WHY:
 * OK used to be clickable with two characters (wrap-symbol-two-chars-2026-12-20).
 * The script keeps OK disabled until one user-perceived character is typed;
 * a script that drifted from the Lua rule would enable OK for an answer the
 * menu then refuses, or refuse an emoji the other drivers accept.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const vm = require('vm');

const paths = require('#paths');

const DIALOG = paths.abs('ergoptia.macos', 'core', 'ui', 'engine', 'dialog_util.lua');
const RULE = paths.abs('ergoptia.shared', 'keyboard', 'engine', 'wrap_symbol_input.lua');
const CORPUS = paths.abs(
	'ergoptia.shared',
	'tests',
	'corpus',
	'hotstrings',
	'caret_steps_vectors.json'
);

const errors = [];
let checks = 0;
const check = (ok, message) => {
	checks += 1;
	if (!ok) errors.push(message);
};

const dialog = fs.readFileSync(DIALOG, 'utf8');
const script = /M\.SYMBOL_PROMPT_JS = \[==\[\n([\s\S]*?)\]==\]/.exec(dialog);
check(script !== null, 'dialog_util.lua declares no SYMBOL_PROMPT_JS script');

const rule = fs.readFileSync(RULE, 'utf8');
const table = /M\.CLUSTER_EXTENDERS = \{([\s\S]*?)\n\}/.exec(rule);
check(table !== null, 'wrap_symbol_input.lua declares no CLUSTER_EXTENDERS table');
const ranges = table
	? [...table[1].matchAll(/\{\s*(0x[0-9A-Fa-f]+),\s*(0x[0-9A-Fa-f]+)\s*\}/g)].map((match) => [
			Number(match[1]),
			Number(match[2])
		])
	: [];
check(ranges.length >= 5, `the shared rule lists only ${ranges.length} range(s)`);

if (script) {
	// The script's top level imports Cocoa; nothing else runs until the dialog.
	const context = vm.createContext({ ObjC: { import: () => undefined } });
	vm.runInContext(script[1], context, { filename: 'SYMBOL_PROMPT_JS' });
	const count = (text) => context.ergoptiCountCharacters(text, ranges);
	const accepts = (text, allowEmpty) => context.ergoptiAcceptsSymbol(text, { ranges, allowEmpty });

	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
	check(corpus.vectors.length >= 10, 'the caret-step corpus lists its vectors');
	for (const vector of corpus.vectors) {
		check(
			count(vector.text) === vector.steps,
			`${vector.name}: the dialog counts ${count(vector.text)}, the corpus ${vector.steps}`
		);
	}

	const one = ['(', '«', '😀', '👍🏽', '👨‍👩‍👧', '🇫🇷', '1️⃣', 'e\u0301', '\u2011'];
	for (const text of one)
		check(accepts(text, false), `the dialog refuses the one character ${text}`);
	for (const text of ['', 'ab', '((', '😀😀', 'e\u0301a', '\t', '\r\n']) {
		check(!accepts(text, false), `the dialog accepts ${JSON.stringify(text)} as one character`);
	}
	check(accepts('', true), 'the closing-symbol dialog refuses the empty answer');
	check(!accepts('ab', true), 'the closing-symbol dialog accepts two characters');
}

if (errors.length > 0) {
	console.error(`FAIL: ${errors.length} wrap symbol input problem(s):`);
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}
console.log(`OK: wrap symbol input (${checks} checks).`);
