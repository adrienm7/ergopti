// tools/test/test-hotstring-palette-search.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search Tests
 * DESCRIPTION:
 * Replays _shared/tests/corpus/hotstring_palette/search_vectors.json against
 * the search the three hosts show (_shared/ui/hotstring_palette/search.js),
 * loaded as the page loads it: a classic script in its own vm context. It pins
 * the accent folding, the trigger found by its word, the exact trigger first
 * and the host's order otherwise, the « #category » filter and pills, the
 * « pause 15 » command and the bounded history of searches.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const shared = require('../lib/repo-paths.cjs').abs('ergoptia.shared');
const source = fs.readFileSync(path.join(shared, 'ui/hotstring_palette/search.js'), 'utf8');
const corpus = JSON.parse(
	fs.readFileSync(path.join(shared, 'tests/corpus/hotstring_palette/search_vectors.json'), 'utf8')
);

const context = vm.createContext({});
vm.runInContext(source + '\nthis.HotstringPaletteSearch = HotstringPaletteSearch;', context);
const Search = context.HotstringPaletteSearch;
// The command words the page passes: « pause » and a localized one.
const PAUSE_WORDS = ['pause', 'pausa'];

let failures = 0;

/**
 * Runs one named check and counts its failure.
 * @param {string} name
 * @param {Function} check
 */
function it(name, check) {
	try {
		check();
		console.log(`  ✓ ${name}`);
	} catch (error) {
		failures += 1;
		console.error(`  ✗ ${name}\n    ${error.message}`);
	}
}

for (const vector of corpus.vectors) {
	it(`search ${vector.id}`, () => {
		const ids = Search.search(corpus.entries, vector.query).map((entry) => entry.id);
		assert.deepEqual(Array.from(ids), vector.ids, `query ${JSON.stringify(vector.query)}`);
	});
}

for (const vector of corpus.pause) {
	it(`pause ${vector.id}`, () => {
		assert.equal(Search.pauseMinutes(vector.query, PAUSE_WORDS), vector.minutes);
	});
}

for (const vector of corpus.categories.vectors) {
	it(`category pills ${vector.id}`, () => {
		const ids = Search.categorySuggestions(corpus.categories.list, vector.query).map(
			(row) => row.id
		);
		assert.deepEqual(Array.from(ids), vector.ids);
	});
}

for (const vector of corpus.categories.accept) {
	it(`category accept ${vector.id}`, () => {
		assert.equal(Search.acceptCategory(vector.query, { id: vector.category }), vector.result);
	});
}

it('every vector id is unique', () => {
	const ids = [
		...corpus.vectors,
		...corpus.pause,
		...corpus.categories.vectors,
		...corpus.categories.accept
	].map((vector) => vector.id);
	assert.equal(new Set(ids).size, ids.length);
});

it('the search never reorders matches that tie, whatever the host order', () => {
	const entries = corpus.entries.slice().reverse();
	const ids = Search.search(entries, 'touche').map((entry) => entry.id);
	assert.deepEqual(
		Array.from(ids),
		entries.filter((entry) => entry.category_label === 'Touche ★').map((entry) => entry.id)
	);
});

it('the history keeps the most recent search first, once, without blanks', () => {
	assert.deepEqual(Array.from(Search.remember(['a', 'b'], 'b')), ['b', 'a']);
	assert.deepEqual(Array.from(Search.remember(['a'], '   ')), ['a']);
	assert.deepEqual(Array.from(Search.remember(['a', '', ' '], ' c ')), ['c', 'a']);
});

it('the history holds at most HISTORY_LIMIT searches', () => {
	let history = [];
	for (let index = 0; index < Search.HISTORY_LIMIT + 5; index += 1)
		history = Search.remember(history, `q${index}`);
	assert.equal(history.length, Search.HISTORY_LIMIT);
	assert.equal(history[0], `q${Search.HISTORY_LIMIT + 4}`);
});

it('a pause is bounded by PAUSE_MAX_MINUTES', () => {
	assert.equal(
		Search.pauseMinutes(`pause ${Search.PAUSE_MAX_MINUTES}`, PAUSE_WORDS),
		Search.PAUSE_MAX_MINUTES
	);
	assert.equal(Search.pauseMinutes(`pause ${Search.PAUSE_MAX_MINUTES + 1}`, PAUSE_WORDS), null);
});

if (failures) {
	console.error(`\n${failures} hotstring palette search check(s) failed.`);
	process.exit(1);
}
console.log('\nHotstring palette search: all checks passed.');
