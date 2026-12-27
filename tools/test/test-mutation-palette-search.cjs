// tools/test/test-mutation-palette-search.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Matching Tests
 * DESCRIPTION:
 * Executes the search of the hotstring palette on small catalogues: what a
 * word is looked for in, which trigger counts as exact and comes first, the
 * order the others keep, the « #category » filters and the pills offered while
 * one types « # ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPaletteSearch } = require('./lib/hotstring-palette-search.cjs');

const Search = loadPaletteSearch();

/** An entry with neutral fields, so only the named ones can match. */
const entry = (id, fields) => ({
	id,
	trigger: 'zz',
	output: 'zz',
	category: 'zz',
	category_label: 'zz',
	...fields
});
/** The ids a query keeps, in order. */
const ids = (entries, query) => Array.from(Search.search(entries, query), (found) => found.id);
/** The same value as plain data of this realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

// ===================================
// ===== 1) Where a word matches =====
// ===================================

assert.deepEqual(ids([entry('a', { trigger: 'cv★' }), entry('b', {})], '★'), ['a'], 'a sign typed');
assert.deepEqual(ids([entry('a', { trigger: ',sig' })], ','), ['a'], 'a sign opening a trigger');
assert.deepEqual(ids([entry('a', { trigger: 's★ig' })], 'si'), ['a'], 'the word starts a trigger');
assert.deepEqual(ids([entry('a', { trigger: 'x★s★g' })], 's.g'), ['a'], 'the word inside it');
assert.deepEqual(ids([entry('a', {}), entry('b', { output: 'hi!' })], '!'), ['b'], 'a sign alone');
assert.deepEqual(ids([entry('a', { output: 'Bonjour' })], 'bon'), ['a'], 'the start of a text');
assert.deepEqual(
	ids([entry('a', { category_label: 'Magic key' }), entry('b', {})], 'magic'),
	['a'],
	'the start of a category name'
);
const keyworded = [entry('a', { keywords: ['Salutation', 'courriel'] }), entry('b', {})];
assert.deepEqual(ids(keyworded, 'salut'), ['a'], 'the start of a keyword');
assert.deepEqual(ids(keyworded, 'riel'), ['a'], 'inside a later keyword');

// ====================================
// ===== 2) Which row comes first =====
// ====================================

const trio = [
	entry('a', { output: 'sig one' }),
	entry('b', { output: 'sig two' }),
	entry('c', { trigger: ',sig' }),
	entry('d', { output: 'sig three' })
];
assert.deepEqual(ids(trio, 'sig'), ['c', 'a', 'b', 'd'], 'the exact trigger, then the host order');
assert.deepEqual(
	ids([entry('a', { trigger: 'a★' }), entry('b', { trigger: '★' })], '★'),
	['b', 'a'],
	'a trigger made of a sign is exact when typed whole'
);
assert.deepEqual(
	ids([entry('a', { output: 'wow!' }), entry('b', { trigger: '?', output: 'hey!' })], '!'),
	['a', 'b'],
	'another sign is not an exact trigger'
);
assert.deepEqual(
	ids([entry('a', { trigger: 'xx', output: 'sig best' }), entry('b', { trigger: 'best' })], 'best'),
	['b', 'a'],
	'one word equal to a trigger comes first'
);
assert.deepEqual(
	ids(
		[
			entry('a', { output: 'best regards' }),
			entry('b', { trigger: 'best', output: 'regards' }),
			entry('c', { output: 'regards, the best' })
		],
		'best regards'
	),
	['a', 'b', 'c'],
	'several words are no trigger: the host order holds, and each word matches apart'
);

// ===================================
// ===== 3) « #category » filters =====
// ===================================

assert.deepEqual(plain(Search.parse(' best   #Perso ')), {
	terms: ['best'],
	categories: ['perso']
});
assert.deepEqual(plain(Search.parse('#')).categories, [], '« # » alone filters nothing yet');
assert.deepEqual(plain(Search.parse('#p')).categories, ['p'], 'one letter already filters');

const filed = [
	entry('id', { category: 'magickey', category_label: 'Étoile' }),
	entry('label', { category: 'c42', category_label: 'Work mail' }),
	entry('other', { category: 'other', category_label: 'Other' })
];
assert.deepEqual(ids(filed, '#magic'), ['id'], 'a category is named by the start of its id');
assert.deepEqual(ids(filed, '#work'), ['label'], 'or by the start of its name');
assert.deepEqual(ids(filed, '#etoile'), ['id'], 'accents folded');
assert.deepEqual(ids(filed, '#ther'), [], 'never by its middle');

// ================================
// ===== 4) The offered pills =====
// ================================

const categories = [
	{ id: 'magickey', label: 'Étoile' },
	{ id: 'c42', label: 'Personal' },
	{ id: 'null', label: 'Null' }
];
const offered = (query) => Array.from(Search.categorySuggestions(categories, query), (c) => c.id);
assert.equal(Search.categoryPrefix('sig #pe'), 'pe', 'the last word is the one completed');
assert.equal(Search.categoryPrefix('#pe '), null, 'a blank ends the completion');
assert.deepEqual(offered('sig #magic'), ['magickey'], 'offered by the id');
assert.deepEqual(offered('#eto'), ['magickey'], 'offered by the name');
assert.deepEqual(offered('#'), ['magickey', 'c42', 'null'], 'every one for « # » alone');
assert.deepEqual(offered('xpe'), [], 'a plain word offers nothing');
assert.deepEqual(offered('abc'), [], 'nor does any other word');
assert.equal(Search.acceptCategory('sig #pe', categories[1]), 'sig #c42 ', 'the words stay');
assert.equal(Search.acceptCategory(undefined, categories[1]), '#c42 ', 'from no query at all');

assert.deepEqual(ids(keyworded, 'absent'), [], 'a word in no field and no keyword lists nothing');

console.log('PASS hotstring palette matching (fields, exact trigger, order, categories, pills)');
