// tools/test/test-lib-corpus-table-pack.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Table Packing Boundary Test
 * DESCRIPTION:
 * Packs tables of every shape and reads them back through the shipped reader:
 * token lengths that mix, counts that are not whole numbers, and words hidden
 * from the text scanners at their first character.
 *
 * ROOT CAUSE ENCODED:
 * The packer has two layouts (columns and words) and two count forms. A table
 * put in the wrong one still parses, and only some of its rows come back wrong.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { TABLE_READER, tableText } = require('../lib/layouts/analysis/corpus-table-pack.cjs');

const read = (text) =>
	vm.runInNewContext(`${TABLE_READER}\nJSON.stringify(Object.entries(${text}))`);

for (const table of [
	{ a: 3 },
	{ e: 9, a: 9, t: 0 },
	{ th: 1e15, he: 12, é: 1 },
	{ the: 5, and: 4, '😀ab': 4 },
	{ abcd: 2, efgh: 1 },
	{ a: 5, bc: 3 },
	{ word: 7, a: 7, bc: 9 },
	{ ab: 1, cd: 0.1 },
	{ ab: 0.1, cd: 0.7 },
	{ ab: 2 ** 53, cd: 1 },
	{ ' ': 4, '"': 2, '\\': 1 }
])
	assert.equal(
		read(tableText(table, [])),
		JSON.stringify(Object.entries(table)),
		JSON.stringify(table)
	);
assert.equal(tableText({}, []), '{}');

// The packing is what the bundle ships: columns for equal lengths, differences for counts.
assert.ok(tableText({ th: 9, he: 7 }, []).includes('"th"'), 'two columns of letters');
assert.ok(tableText({ th: 9, he: 7 }, []).includes('-9,2'), 'the falls between whole counts');
assert.ok(tableText({ th: 0.7, he: 0.1 }, []).includes('=0.7,0.1'), 'fractions as they are');

// Words are split at spaces, so mixed lengths refuse what a split would lose.
for (const table of [{ '': 1 }, { '': 1, ab: 1 }, { ab: 1, 'c d': 1 }, { 'four letters': 1 }])
	assert.throws(() => tableText(table, []), /empty token or a space/, JSON.stringify(table));

// A forbidden word is escaped where it starts, and nowhere else.
assert.ok(tableText({ ab: 9, uac: 3 }, [/\buac\b/]).includes('"ab \\u0075ac"'));
assert.ok(tableText({ uac: 9, ab: 3 }, [/\buac\b/]).includes('"\\u0075ac ab"'));
assert.ok(tableText({ ab: 9, c: 3 }, [/c/]).includes('"ab \\u0063"'));
assert.ok(tableText({ ab: 9, uac: 3, uacs: 1 }, [/UAC/i]).includes('"ab \\u0075ac \\u0075acs"'));
assert.equal(
	read(tableText({ ab: 9, uac: 3 }, [/\buac\b/, /\bab\b/])),
	JSON.stringify([
		['ab', 9],
		['uac', 3]
	])
);
// A pattern the escape itself matches can never be hidden: it is refused by name.
assert.throws(() => tableText({ ab: 9, 'c"': 3 }, [/\\/]), /no escaping hides \\ /);

// The reader's own text documents both parameters without a hole in it.
const [comment] = /^\/\*\*\n(?: \* +\S.*\n)+ \*\/\n/.exec(TABLE_READER) ?? [''];
for (const name of ['columns', 'counts', '@returns'])
	assert.ok(comment.includes(name), `the reader's header explains ${name}`);
assert.ok(!/^\s*$/m.test(TABLE_READER), 'the reader ships no empty line');
console.log('[OK] corpus table packing: every table shape reads back whole.');
