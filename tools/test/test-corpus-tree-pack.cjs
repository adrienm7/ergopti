// tools/test/test-corpus-tree-pack.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Tree Packing Guard
 * DESCRIPTION:
 * Packs the characters, pairs and triples of small texts and reads them back
 * with the reader the corpus files carry, then those of every shipped corpus.
 *
 * ROOT CAUSE ENCODED:
 * The order of these tables decides every tie of the analysis, and the packed
 * text no longer holds it: the reader makes it again from the counts. A table
 * in another order, or a prefix pruned from its own table, would come back
 * wrong without any error.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { TREE_READER, treeText } = require('../lib/layouts/analysis/corpus-tree-pack.cjs');

const PATTERNS = [/\bUAC\b/i, /powershell/i];
const unpack = (text) => new Function(`${TREE_READER}\nreturn ${text};`)();
/** A table as its rows, since the order of its tokens must come back too. */
const rows = (tables) => JSON.stringify(Object.values(tables).map(Object.entries));

/** The tables of a text, in the order the generator gives them. */
function count(text, kept = () => true) {
	const characters = Array.from(text);
	const [chars, bigrams, trigrams] = [1, 2, 3].map((length) => {
		const table = {};
		for (let at = 0; at + length <= characters.length; at++) {
			const token = characters.slice(at, at + length).join('');
			table[token] = (table[token] || 0) + 1;
		}
		return Object.fromEntries(
			Object.entries(table)
				.filter(([token]) => kept(token))
				.sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1))
		);
	});
	return { chars, bigrams, trigrams };
}

// ==============================
// ==============================
// ======= 1/ Small texts =======
// ==============================
// ==============================

/** More distinct counts than one digit of a rank holds, and than two would without a carry. */
const RANKS = 200;
const everyRank = { chars: { a: 1 }, bigrams: { ab: 1 }, trigrams: {} };
for (let rank = RANKS; rank > 0; rank--)
	everyRank.trigrams[`ab${String.fromCharCode(0x4e00 + rank)}`] = rank * 3;

for (const tables of [
	count('the cat and the hat and the bat'),
	// Characters of two code units at each place, and an accent of its own.
	count('😀a😀b😀😁é😀e\u0301a😀'),
	// Digits, which an object lists first whatever their count.
	count('1 12 123 1234 12 1 a1b22'),
	count('" \\ \' "" \\\\ <a> \t\t é'),
	// Pairs and characters pruned while a triple they start stayed.
	count('abcabcabd', (token) => token !== 'ab' && token !== 'a'),
	count('😀bc😀bd', (token) => token !== '😀b' && token !== '😀'),
	// The high digit of a rank, and counts no 32-bit number holds.
	everyRank,
	{ chars: { a: 2 ** 52, b: 3 }, bigrams: { ab: 2 ** 40 }, trigrams: { aba: 2 ** 41, abb: 1 } },
	{ chars: { a: 1 }, bigrams: {}, trigrams: {} },
	{ chars: {}, bigrams: {}, trigrams: {} }
]) {
	const text = treeText(tables, PATTERNS);
	assert.equal(rows(unpack(text)), rows(tables), text);
}

// What follows a character stands together in the text, where it may spell a scanned word.
const spelled = { chars: { ' ': 4 }, bigrams: { ' A': 1, ' C': 1, ' U': 1 }, trigrams: {} };
assert.match(treeText(spelled, []), /"ACU"/);
assert.doesNotMatch(treeText(spelled, [/ACU/]), /ACU/);
assert.equal(rows(unpack(treeText(spelled, [/ACU/]))), rows(spelled));

const none = { chars: {}, bigrams: {}, trigrams: {} };
for (const [table, refusal] of [
	[{ chars: { a: 1, b: 2 } }, /chars: not the largest count first/],
	[{ bigrams: { zz: 3, aa: 3 } }, /bigrams: not the largest count first/],
	[{ trigrams: { abc: 0.5 } }, /trigrams: "abc" is counted 0\.5 times/],
	[{ trigrams: { ab: 1 } }, /trigrams: "ab" is no n-gram of 3/],
	[{ bigrams: { 'a\n': 1 } }, /bigrams: "a\\n" is no n-gram of 2/]
])
	assert.throws(() => treeText({ ...none, ...table }, PATTERNS), refusal);

// ===================================
// ===================================
// ======= 2/ Shipped Corpora ========
// ===================================
// ===================================

const FOLDER = repoPaths.abs('analyzer', '_generated');
const files = fs.readdirSync(FOLDER).filter((file) => file.startsWith('corpus_'));
assert.ok(files.length > 50, `${files.length} corpus files`);
for (const file of files) {
	const sandbox = vm.createContext({});
	vm.runInContext(fs.readFileSync(path.join(FOLDER, file), 'utf8'), sandbox);
	const [tables] = Object.values(vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox));
	const { chars, bigrams, trigrams } = tables;
	// The writer refuses an order the counts do not give.
	assert.equal(
		rows(unpack(treeText({ chars, bigrams, trigrams }, []))),
		rows({ chars, bigrams, trigrams }),
		file
	);
}

console.log(`[OK] corpus trees: ${files.length} corpora read back unchanged and in order.`);
