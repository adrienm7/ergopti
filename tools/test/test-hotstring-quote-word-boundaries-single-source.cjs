// tools/test/test-hotstring-quote-word-boundaries-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Quote Word Boundaries Single Source
 * DESCRIPTION:
 * A word-start (`is_word`) trigger fires after a curly quote, the typographic
 * apostrophe, the French opening guillemet, a no-break space (U+00A0, U+202F) and
 * the other languages' opening quotes on every OS
 * (decision-guillemet-and-no-break-space-open-a-word,
 * decision-apostrophe-and-foreign-quotes-open-a-word). Windows spells those
 * characters as HOTSTRINGS_QUOTE_WORD_BOUNDARIES
 * (hotstrings/engine/matcher/engine_main.ahk) and macOS and Linux as
 * HOTSTRING_QUOTE_WORD_BOUNDARIES in _shared/core/text/engine/utils_core.lua,
 * which is_hotstring_word_char consults. Until 2026-12-21 only Windows had
 * the set, so "“coeur" became "“cœur" there and stayed as typed on the two
 * Lua drivers. The browser engine (hotstrings-web matcher.ts) and the layout
 * analyser (shortcut_typing.js) port the rule, and had kept the older one. This
 * gate holds the four copies to one set of non-ASCII characters; the shared
 * hotstring corpus (vectors.json, word_boundary_after_*) pins the behaviour.
 *
 * It also holds the word terminators the Windows engine starts with to the ones
 * the shared catalogue ships enabled. boot.ahk replaces them, but the unit suite
 * never runs it: with both apostrophes listed, it tested a set no user has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

/** The set every engine holds: \u00A0 « ‘ ’ ‚ “ ” „ \u202F ‹ › » 「 『. */
const DECIDED = [
	0xa0, 0xab, 0xbb, 0x2018, 0x2019, 0x201a, 0x201c, 0x201d, 0x201e, 0x202f, 0x2039, 0x203a, 0x300c,
	0x300e
];

/** Reads a file below a folder of the paths manifest. */
const read = (id, ...parts) => fs.readFileSync(repoPaths.abs(id, ...parts), 'utf8');

/** The non-ASCII codepoints of the Windows constant, in hexadecimal. */
function windowsQuotes() {
	const source = read('ergoptia.windows', 'hotstrings', 'engine', 'matcher', 'engine_main.ahk');
	const line = /^global HOTSTRINGS_QUOTE_WORD_BOUNDARIES := (.+)$/m.exec(source);
	assert.ok(line, 'engine_main.ahk declares HOTSTRINGS_QUOTE_WORD_BOUNDARIES');
	const codes = [...line[1].matchAll(/Chr\(0x([0-9A-Fa-f]+)\)/g)].map((match) =>
		parseInt(match[1], 16)
	);
	assert.ok(codes.length > 0, 'HOTSTRINGS_QUOTE_WORD_BOUNDARIES is spelled with Chr()');
	return codes.filter((code) => code > 127).sort((a, b) => a - b);
}

/** The codepoints of the Lua table, decoded from its byte escapes. */
function sharedQuotes() {
	const source = read('ergoptia.shared', 'core', 'text', 'engine', 'utils_core.lua');
	const body = /M\.HOTSTRING_QUOTE_WORD_BOUNDARIES = \{([\s\S]*?)\n\}/.exec(source);
	assert.ok(body, 'utils_core.lua declares M.HOTSTRING_QUOTE_WORD_BOUNDARIES');
	const codes = [];
	for (const match of body[1].matchAll(/\["((?:\\\d{1,3})+)"\]\s*=\s*true/g)) {
		const bytes = [...match[1].matchAll(/\\(\d{1,3})/g)].map((byte) => Number(byte[1]));
		codes.push(Buffer.from(bytes).toString('utf8').codePointAt(0));
	}
	assert.ok(codes.length > 0, 'M.HOTSTRING_QUOTE_WORD_BOUNDARIES lists quotes');
	return codes.sort((a, b) => a - b);
}

/** The codepoints a JavaScript port lists as \\uXXXX escapes in its constant. */
function scriptQuotes(file, declaration) {
	const source = fs.readFileSync(file, 'utf8');
	const line = declaration.exec(source);
	assert.ok(line, `${path.basename(file)} declares QUOTE_WORD_BOUNDARIES`);
	return [...line[1].matchAll(/\\u([0-9A-Fa-f]{4})/g)]
		.map((match) => parseInt(match[1], 16))
		.sort((a, b) => a - b);
}

const windows = windowsQuotes();
const shared = sharedQuotes();
const web = scriptQuotes(
	repoPaths.abs('hotstrings_web', 'src', 'web', 'matcher.ts'),
	/^const QUOTE_WORD_BOUNDARIES =\s+'([^']+)';$/m
);
const analyser = scriptQuotes(
	repoPaths.abs('analyzer', 'src', 'common', 'shortcut_typing', 'shortcut_typing.js'),
	/^\tconst QUOTE_WORD_BOUNDARIES = new Set\(\s*'([^']+)'\s*\);$/m
);
assert.deepEqual(windows, DECIDED, 'Windows opens a word after the decided characters');
assert.deepEqual(shared, windows, 'the Lua quote word boundaries are the Windows ones');
assert.deepEqual(web, windows, 'the browser engine quote word boundaries are the Windows ones');
assert.deepEqual(
	analyser,
	windows,
	'the layout analyser quote word boundaries are the Windows ones'
);

/** The characters the catalogue enables by default, without the magic key. */
function shippedTerminators() {
	// The spec is CommonJS inside an ESM package: load it as its codegen does.
	const source = read('ergoptia.shared', 'core', 'text', 'data', 'domain', 'Terminators.spec.js');
	const spec = { exports: {} };
	new Function('module', 'exports', source)(spec, spec.exports);
	const { TERMINATOR_DEFS } = spec.exports;
	return TERMINATOR_DEFS.filter(
		(entry) => entry.default_enabled === true && entry.key !== 'star'
	).flatMap((entry) => entry.chars);
}

/** The characters of every plain word-terminator literal in one AutoHotkey file. */
function windowsTerminators(...parts) {
	const line = /^(?:global |\t)HSE_WORD_TERMINATORS := "([^"]+)"$/m.exec(read(...parts));
	assert.ok(line, `${parts[parts.length - 1]} spells HSE_WORD_TERMINATORS as one literal`);
	const escapes = { '`t': '\t', '`r': '\r', '`n': '\n' };
	return [...line[1].replace(/`[trn]/g, (escape) => escapes[escape])];
}

const shipped = shippedTerminators().sort();
assert.ok(
	shipped.includes(' ') && shipped.length > 5,
	'the catalogue enables the basic terminators'
);
for (const file of [
	['ergoptia.windows', 'hotstrings', 'engine', 'matcher', 'engine_main.ahk'],
	['ergoptia.windows', 'tests', 'support', 'hotstrings', 'registry_scope.ahk']
])
	assert.deepEqual(
		windowsTerminators(...file).sort(),
		shipped,
		`${file[file.length - 1]} starts from the word terminators the catalogue ships enabled`
	);

console.log(
	`[OK] ${shared.length} quote word boundaries agree on Windows, macOS, Linux, the web engine and the analyser: ` +
		shared.map((code) => `U+${code.toString(16).toUpperCase().padStart(4, '0')}`).join(', ')
);
