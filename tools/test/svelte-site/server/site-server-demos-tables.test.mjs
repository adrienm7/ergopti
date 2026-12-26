// tools/test/svelte-site/server/site-server-demos-tables.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Demo Tables
 * DESCRIPTION:
 * Runs the tables of lib/server/learn-demos.server.js: measures of several
 * layouts, the most frequent letters of a text and the keys by use.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadDemos } from '../support/site-demos-world.mjs';

const t = (key, vars) => (vars ? `${key}${JSON.stringify(vars)}` : key);

const result = (layout, sfb, roll) => ({ layout, metrics: { sfb, roll } });
const metrics = {
	metrics: [
		{ id: 'sfb', name: 'n-sfb', unit: '%', digits: 2, better: 'lower' },
		{ id: 'roll', name: 'n-roll', unit: 'mm', digits: 1, better: 'higher' }
	],
	corpora: [
		{ id: 'other', results: [] },
		{ id: 'en_wikipedia_1m', results: [result('b', 2, 5), result('a', 1, 4), result('c', 3, 9)] },
		{ id: 'fr_wikipedia_1m', results: [result('a', 1, 4)] }
	]
};
const table = (options) =>
	loadDemos({
		drawings: { m: { default: { kind: 'measures', ...options } } },
		metrics
	});
const digits = (value, count) =>
	`${value}{"minimumFractionDigits":${count},"maximumFractionDigits":${count}}`;

test('one measure of several layouts, the best first, with bars', async () => {
	const world = await table({ measures: ['sfb'], layouts: ['b', 'c', 'a'] });
	assert.equal(world.demo('m'), '[table]');
	const [caption, heads, rows] = world.tables[0];
	assert.equal(
		caption,
		t('learn.demos.measures.caption', { text: 'learn.figures.corpora.en_wikipedia_1m' })
	);
	assert.deepEqual(heads, ['learn.demos.measures.layout', 'en n-sfb (%)']);
	assert.deepEqual(
		rows,
		['a', 'b', 'c'].map((id, i) => [`Name ${id}`, { text: digits(i + 1, 2), bars: true }])
	);
});

test('several measures sorted on the one named, without bars', async () => {
	const world = await table({ measures: ['sfb', 'roll'], sort: 'roll', layouts: ['a', 'b', 'c'] });
	world.demo('m');
	const [, heads, rows] = world.tables[0];
	assert.deepEqual(heads, ['learn.demos.measures.layout', 'en n-sfb (%)', 'en n-roll (mm)']);
	assert.deepEqual(rows[0], [
		'Name c',
		{ text: digits(3, 2), bars: false },
		{ text: digits(9, 1), bars: false }
	]);
	assert.deepEqual(
		rows.map(([name]) => name),
		['Name c', 'Name b', 'Name a']
	);
	const first = await table({ measures: ['sfb', 'roll'], layouts: ['b', 'a'] });
	first.demo('m');
	assert.equal(first.tables[0][2][0][0], 'Name a');
});

test('the text measured is that of the page’s language, which must hold each layout', async () => {
	const world = await table({ measures: ['sfb'], layouts: ['b'] });
	assert.throws(
		() => world.demo('m', 's', 'fr'),
		new Error('learn: b is not measured on fr_wikipedia_1m')
	);
});

test('the most frequent letters of a text, capitals counted with them', async () => {
	const tables = {
		c: {
			chars: { z: 4, a: 20, e: 30, E: 10, ' ': 25, 1: 5, b: 6 },
			bigrams: { es: 3, 'e ': 5, "'s": 2 },
			trigrams: { les: 1 }
		}
	};
	const ngram = (size, count) =>
		loadDemos({
			drawings: { n: { default: { kind: 'ngrams', corpus: 'c', size, count } } },
			tables
		});
	const share = (value) => ({
		text: `${value}{"style":"percent","minimumFractionDigits":2}`,
		bars: true
	});
	const world = await ngram(1, 3);
	assert.equal(world.demo('n'), '[table]');
	assert.deepEqual(world.tables[0], [
		t('learn.demos.ngrams.caption_1', { text: 'learn.figures.corpora.c' }),
		['learn.demos.ngrams.head_1', 'learn.demos.ngrams.share'],
		[
			['e', share(0.4)],
			['a', share(0.2)],
			['b', share(0.06)]
		]
	]);
	const pairs = await ngram(2, 5);
	pairs.demo('n');
	assert.deepEqual(pairs.tables[0][2], [['es', share(0.3)]]);
	const triples = await ngram(3, 5);
	triples.demo('n');
	assert.deepEqual(triples.tables[0][2], [['les', share(1)]]);
});

test('the keys by use are the figure an article draws', async () => {
	const world = await loadDemos({
		drawings: { h: { default: { kind: 'heat', layout: 'l', corpus: 'c' } } }
	});
	assert.equal(world.demo('h'), 'heat');
	const [line, id, words] = world.figured[0];
	assert.equal(line, '::figure{name="key-use" layout="l" corpus="c"}');
	assert.equal(id, 'd');
	assert.deepEqual(Object.keys(words), ['language', 't', 'number']);
	assert.equal(words.language, 'en');
	assert.equal(words.t('k'), 'k');
	assert.equal(words.number(1), '1');
});
