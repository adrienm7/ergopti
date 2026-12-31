// packages/services/search/tests/common/unit/search.test.js

/**
 * What a search answers (search_cases.json), and what the data of a language must be: the ports are held to the same
 * answers by tools/test/test-search-ports.cjs.
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { createIndex, languages } = require('../../../src/node/index.js');

const { entries, near, cases } = JSON.parse(
	fs.readFileSync(path.join(__dirname, 'search_cases.json'), 'utf8')
);
const LANGUAGES = path.join(__dirname, '..', '..', '..', 'catalog', 'common', 'languages');
const index = createIndex(entries, { near });

for (const { query, best, sure, kinds, title, never = [], order, why } of cases)
	test(`« ${query} »${why ? `: ${why}` : ''}`, () => {
		const found = index.search(query);
		if (best === null) return assert.deepEqual(found, []);
		const [first] = found;
		assert.equal(first?.id, best);
		assert.ok(first.score > 0 && first.score <= 1, `score ${first.score}`);
		if (sure !== undefined) assert.equal(first.sure, sure, `score ${first.score}`);
		if (kinds)
			assert.deepEqual(
				first.reasons.map(({ kind }) => kind),
				kinds
			);
		if (title) assert.deepEqual(first.highlights.title, title);
		if (order)
			assert.deepEqual(
				found.slice(0, order.length).map(({ id }) => id),
				order
			);
		for (const id of never) assert.ok(!found.some((hit) => hit.id === id), `${id} came`);
		assert.equal(new Set(found.map(({ id }) => id)).size, found.length, 'an id came twice');
	});

test('a slip onto a key beside the right one counts less than another', () => {
	const score = (options) => createIndex(entries, options).search('cpque')[0].score;
	assert.ok(score({ near }) > score({}));
});

test('no more answers than asked', () => {
	assert.equal(index.search('boulangerie', { limit: 1 }).length, 1);
});

test('a language without words is refused by its name', () => {
	assert.throws(() => createIndex([{ id: 'a', title: 'b', language: 'xx' }]), /language xx/);
});

test('the words of each language are written as the engine reads them', () => {
	const { split } = require('../../../src/node/index.js');
	for (const code of languages) {
		const { empty, endings, sounds, root } = JSON.parse(
			fs.readFileSync(path.join(LANGUAGES, `${code}.json`), 'utf8')
		);
		for (const word of empty) assert.deepEqual(split(word), [word], `${code}: ${word}`);
		assert.equal(new Set(empty).size, empty.length, `${code}: a word twice`);
		assert.ok(root >= 1, code);
		const lengths = endings.map((ending) => ending.length);
		assert.deepEqual(
			lengths,
			[...lengths].sort((a, b) => b - a),
			`${code}: a longer ending comes first`
		);
		for (const pair of sounds) assert.ok(pair.length === 2 && pair[0] !== '', `${code}: ${pair}`);
	}
});
