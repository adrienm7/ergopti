// tools/test/test-hotstring-quote-word-boundaries-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Quote Word Boundaries Single Source
 * DESCRIPTION:
 * A word-start (`is_word`) trigger fires after a curly double quote on every
 * OS. Windows spells those quotes as HOTSTRINGS_QUOTE_WORD_BOUNDARIES
 * (hotstrings/engine/matcher/engine_main.ahk) and macOS and Linux as
 * HOTSTRING_QUOTE_WORD_BOUNDARIES in _shared/core/text/engine/utils_core.lua,
 * which is_hotstring_word_char consults. Until 2026-12-21 only Windows had
 * the set, so "“coeur" became "“cœur" there and stayed as typed on the two
 * Lua drivers. This gate holds both copies to one set of non-ASCII quotes;
 * the shared hotstring corpus (vectors.json, word_boundary_after_curly_*)
 * pins the behaviour itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');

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

const windows = windowsQuotes();
const shared = sharedQuotes();
assert.deepEqual(shared, windows, 'the Lua quote word boundaries are the Windows ones');
console.log(
	`[OK] ${shared.length} quote word boundaries agree on Windows, macOS and Linux: ` +
		shared.map((code) => `U+${code.toString(16).toUpperCase().padStart(4, '0')}`).join(', ')
);
