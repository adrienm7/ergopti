// tools/test/test-corpus-table-pack.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Table Packing Guard
 * DESCRIPTION:
 * Packs tables of every shape and reads them back with the reader the corpus
 * files carry.
 *
 * ROOT CAUSE ENCODED:
 * Packed end to end, two neighbouring n-grams can spell a word the text scanners
 * refuse, which no token held alone; and a table that came back in another order
 * would change every tie the analysis breaks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TABLE_READER, tableText } = require('../lib/layouts/analysis/corpus-table-pack.cjs');

const PATTERNS = [/\bUAC\b/i, /powershell/i, /\bhs\./];
const unpack = (text) => new Function(`${TABLE_READER}\nreturn ${text};`)();

for (const table of [
	{ e: 9, '😀': 9, 1: 7, '"': 7, '\\': 1 },
	{ 'e ': 5, ' e': 5, 'é,': 2 },
	{ ' ua': 4, 'c b': 4, ' hs': 4, '. a': 4 },
	{ ab: 45050.87109375, ba: 0.1, cd: 0.1 },
	// Characters of one and of two code units in a column, an integer key, long
	// tokens, a line break, and ties in no order at all.
	{ abc: 1e13, 'é😀a': 40, 'ab ': 36, 123: 35, 'z\n"': 35, aaa: 0 },
	{ abcd: 2, efgh: 2 },
	{ zz: 3, aa: 3, bb: 1 },
	{ completepowershell: 3, uac: 2, plain: 1 },
	{ a: 1 },
	{}
]) {
	const text = tableText(table, PATTERNS);
	for (const pattern of PATTERNS) assert.doesNotMatch(text, pattern);
	// Compared as text: the order of the tokens must come back too.
	assert.equal(JSON.stringify(unpack(text)), JSON.stringify(table));
}
assert.throws(() => tableText({ 'two words': 2, one: 1 }, PATTERNS), /empty token or a space/);

console.log('[OK] corpus tables: read back unchanged and in order, no scanned word in the text.');
