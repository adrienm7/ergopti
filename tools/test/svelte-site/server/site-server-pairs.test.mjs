// tools/test/svelte-site/server/site-server-pairs.test.mjs

/**
 * ==============================================================================
 * MODULE: Compared Pairs Behavior
 * DESCRIPTION:
 * What the page of two compared layouts shows, over measures and words written
 * in the pairs world.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadPairs, MEASURES, world } from '../support/site-pairs-world.mjs';

const NB = '\u00a0';
const NAME = 'Mine\u2011Board';
const OTHER = 'Other\u2011Layout';

test('the pairs have one address each, their names never cut', async () => {
	const { pairAddresses, pairLinks, pairPage } = await loadPairs();
	assert.deepEqual(pairAddresses(), ['ours-vs-other']);
	assert.deepEqual(pairLinks(), [{ path: '/compare/ours-vs-other', names: [NAME, OTHER] }]);
	assert.equal(pairPage('en', 'other-vs-ours'), null);
});

test('the head of the page, its words and its layouts', async () => {
	const { pairPage } = await loadPairs();
	const page = pairPage(undefined, 'ours-vs-other');
	assert.equal(page.path, '/compare/ours-vs-other');
	assert.equal(page.reviewed, undefined, 'the day of a review stays in the file');
	assert.equal(page.words.title, 'Title of Prod');
	const [ours, other] = page.layouts;
	const { svg: oursSvg, ...oursFacts } = ours;
	const { svg: otherSvg, ...otherFacts } = other;
	assert.deepEqual(oursFacts, {
		slug: 'ours',
		name: NAME,
		credit: `${NAME} 2`,
		author: 'MIT',
		homepage: null,
		about: 'file',
		ours: true
	});
	assert.deepEqual(otherFacts, {
		slug: 'other',
		name: OTHER,
		credit: OTHER,
		author: 'Bo, CC BY-SA 4.0',
		homepage: 'https://o.test',
		about: 'About',
		ours: false
	});
	// Only the letter both put on the same key is marked.
	const marked = { single: 'base', keys: { R1: { classes: ['same-key'] } } };
	assert.deepEqual(oursSvg, { model: 'mine', options: marked, id: 'board-ours' });
	assert.deepEqual(otherSvg, { model: 'Measured Other', options: marked, id: 'board-other' });
});

test('a layout whose file is here is drawn with its keys to press', async () => {
	const given = world();
	given.pressed = ['m_mine'];
	const { pairPage } = await loadPairs(given);
	const [ours, other] = pairPage('fr', 'ours-vs-other').layouts;
	assert.equal(ours.pressed, 'fr');
	assert.deepEqual(
		[ours.svg.name, ours.svg.keys],
		['board-ours', { R1: { classes: ['same-key'] } }]
	);
	assert.ok(!('pressed' in other));
});

test('the scores by text, and every measure on each language', async () => {
	const { pairPage } = await loadPairs();
	const page = pairPage('en', 'ours-vs-other');
	const cell = (slug, value, best) => ({ slug, value, best });
	assert.deepEqual(page.languages, ['fr', 'en']);
	assert.deepEqual(
		page.texts.map(({ language, rows }) => [language, rows.map(({ id }) => id)]),
		[
			['fr', ['fr_wikipedia_1m']],
			['en', ['en_wikipedia_1m']],
			['code', ['js']]
		]
	);
	assert.deepEqual(page.texts[0].rows[0], {
		id: 'fr_wikipedia_1m',
		licence: 'L1',
		url: 'u1',
		cells: [
			cell('fr_wikipedia_1m-ours', '110.0', true),
			cell('fr_wikipedia_1m-other', '100.0', false)
		]
	});
	assert.deepEqual(page.texts[2].rows[0].cells, [
		cell('js-ours', '90.0', false),
		cell('js-other', '120.0', true)
	]);
	assert.deepEqual(
		page.measures.map(({ id }) => id),
		MEASURES
	);
	assert.deepEqual(page.measures[0], {
		id: 'sfb',
		name: 'en:name-sfb',
		cells: [
			cell('fr-ours', '1.00%', true),
			cell('fr-other', '3.00%', false),
			cell('en-ours', '2.00%', false),
			cell('en-other', '2.00%', false)
		]
	});
	assert.equal(page.measures[1].cells[0].value, '1.00');
	assert.equal(page.measures.at(-1).cells[0].value, `1${NB}mm`);
	assert.deepEqual(page.fingers, { id: 'fr_wikipedia_1m', layouts: ['m_mine', 'm_other'] });
	assert.equal(page.near, '2%');
	const french = (await loadPairs()).pairPage('fr', 'ours-vs-other');
	assert.equal(french.near, `2${NB}%`);
	assert.equal(french.measures[0].cells[0].value, `1,00${NB}%`);
	assert.equal(french.measures.at(-1).cells[0].value, `1${NB}mm`);
});

test('the table of facts marks the better cell, and a real lack', async () => {
	const { pairPage } = await loadPairs();
	const cell = (slug, value, best, good) => ({ slug, value, best, good });
	assert.deepEqual(pairPage('en', 'ours-vs-other').facts, [
		{
			id: 'score',
			name: 'en:compare.pair.facts.rows.score',
			cells: [cell('ours', '110.0', true), cell('other', '100.0', false)]
		},
		{
			id: 'bigrams',
			name: 'en:compare.pair.facts.rows.bigrams',
			cells: [cell('ours', '1.00%', true, true), cell('other', '3.00%', false, false)]
		},
		{
			id: 'own',
			name: 'en:compare.pair.facts.rows.own',
			cells: [cell('ours', 'yes', false), cell('other', 'no', true)]
		}
	]);
	const given = world();
	delete given.words.en.facts.own;
	const without = await loadPairs(given);
	assert.throws(
		() => without.pairPage('en', 'ours-vs-other'),
		new Error('layout comparison: no words for the fact own')
	);
});

test('the sources and the link to the comparer, French spaced', async () => {
	const { pairPage } = await loadPairs();
	const english = pairPage('en', 'ours-vs-other');
	assert.deepEqual(english.sources, [
		{ language: 'fr', url: 's1', title: `Une source${NB}:` },
		{ language: 'en', url: 's2', title: 'A source :' },
		{ url: 's3', title: 'Both :' }
	]);
	assert.equal(
		english.lab,
		'/lab/c?corpus=fr_wikipedia_1m&layouts=m_mine%2Cm_other&details=m_mine&versus=m_other'
	);
	const french = pairPage('fr', 'ours-vs-other');
	assert.equal(french.sources[2].title, `Les deux${NB}:`);
	assert.equal(french.words.title, `Titre${NB}: Prod`);
	assert.equal(french.layouts[1].about, 'À propos');
});

test('every slot of the words is filled from the measures and the files', async () => {
	const slots = {
		'{ahead.ours.fr}': '1',
		'{ahead.texts.en}': '1',
		'{average.ours.fr}': '110.0',
		'{average.qwerty.fr}': '1,234.5',
		'{fewer.fr.sfb.ours}': '67%',
		'{license.other}': 'CC BY-SA 4.0',
		'{finger.fr.0.ours}': '11.0%',
		'{finger.en.1.other}': '2.0%',
		'{kept.letters.x}': '3',
		'{kept.each_other.x}': '1',
		'{kept.qwerty.ours}': '0',
		'{keys.symbols.x}': '3',
		'{keys.ours.base}': '2',
		'{keys.ours.option}': '1',
		'{keys.other.base}': '0',
		'{quoted.n}': '1,234',
		'{quoted.day}': '5 March 2026',
		'{quoted.month}': 'March 2026',
		'{quoted.text}': 'as is',
		'{quoted.half}': '2026-03-0',
		'{reference.fr}': '1,234.5',
		'{version.ours}': '2',
		'{fr.sfb.ours}': '1.00%',
		'{en.mark.other}': '100.0'
	};
	const given = world();
	given.words.en.slots = Object.keys(slots);
	const page = (await loadPairs(given)).pairPage('en', 'ours-vs-other');
	assert.deepEqual(page.words.slots, Object.values(slots));
});

/** The page of a changed world must refuse to build. */
async function refuses(change, message) {
	const given = world();
	change(given, given.catalogue.pairs[0]);
	const { pairPage } = await loadPairs(given);
	assert.throws(() => pairPage('en', 'ours-vs-other'), new Error(`layout comparison: ${message}`));
}

test('a slot the data cannot fill stops the build', async () => {
	const slot = (text) => (given) => (given.words.en.slot = text);
	await refuses(slot('{ahead.ours.fr} {quoted.none}'), 'a quoted figure has no value');
	await refuses(slot('{kept.azerty.ours}'), 'no azerty here');
	await refuses(slot('{keys.ours.shift}'), 'no layer shift');
	await refuses(slot('{fr.sfb.third}'), 'third is not of this pair');
});

test('a claim, a file or a layout the data contradicts stops the build', async () => {
	await refuses(
		(g, pair) => (pair.claims = { 'fr.sfb': 'other' }),
		'on fr.sfb the words say other, the data ours'
	);
	await refuses(
		(g, pair) => (pair.half = { 'fr.sfb': 'other' }),
		'on fr.sfb, other has more than half'
	);
	await refuses(
		(g, pair) => (pair.averages = { en: ['m_mine', 'm_other'] }),
		'in en, m_mine does not beat m_other'
	);
	await refuses((g, pair) => (pair.level_averages = ['fr']), 'in fr, ours is ahead');
	await refuses(
		(g, pair) => (pair.files.right_hand = { other: ['e'], ours: ['e', 't'] }),
		'the file of ours (t) no longer agrees'
	);
	await refuses(
		(g, pair) => (pair.files.digits = { ours: 'option' }),
		'the file of ours (1) no longer agrees'
	);
	await refuses(
		(g, pair) => (pair.files.digits = { ours: 'base', other: 'base' }),
		'the file of other (1) no longer agrees'
	);
	await refuses(
		(given) => (given.ways['Measured Other'][')'] = { code: 'D4', layer: 'option' }),
		'the file of other (D4) no longer agrees'
	);
});

test('nothing kept from another board, and symbols of the Option layer on the letter rows', async () => {
	const given = world();
	given.catalogue.pairs[0].files = {
		nothing_kept_from: 'qwerty',
		symbols_on_letter_rows: ['ours']
	};
	const fine = await loadPairs(given);
	assert.ok(fine.pairPage('en', 'ours-vs-other'));
	await refuses(
		(g, pair) => (pair.files = { nothing_kept_from: 'm_other' }),
		'the file of ours (m_other) no longer agrees'
	);
});

test('a layout or words that are missing stop the build', async () => {
	const unmeasured = world();
	unmeasured.catalogue.layouts.other.metrics = 'gone';
	const { pairPage } = await loadPairs(unmeasured);
	assert.throws(
		() => pairPage('en', 'ours-vs-other'),
		new Error('layout comparison: gone is not measured')
	);
	const unnamed = world();
	unnamed.catalogue.pairs[0].layouts = ['ours', 'lost'];
	const lost = await loadPairs(unnamed);
	assert.equal(lost.pairAddresses()[0], 'ours-vs-lost');
	assert.throws(
		() => lost.pairPage('en', 'ours-vs-lost'),
		new Error('layout comparison: no layout lost')
	);
	const wordless = world();
	delete wordless.words.fr;
	const english = await loadPairs(wordless);
	assert.throws(
		() => english.pairPage('fr', 'ours-vs-other'),
		new Error('layout comparison: ours-vs-other has no fr')
	);
});

test('a pair may declare no half, average or file of its own', async () => {
	const given = world();
	const [pair] = given.catalogue.pairs;
	delete pair.half;
	delete pair.averages;
	delete pair.level_averages;
	pair.files = {};
	const { pairPage } = await loadPairs(given);
	assert.equal(pairPage('en', 'ours-vs-other').path, '/compare/ours-vs-other');
});

test('a fact without a value, a layout without a license and a second file', async () => {
	const given = world();
	given.content.layouts.unshift({ id: 'another', name: 'Another' });
	delete given.content.layouts[1].licence;
	given.catalogue.layouts.ours.facts.homepage = null;
	delete given.content.layouts[1].about;
	const { pairPage } = await loadPairs(given);
	const [ours] = pairPage('en', 'ours-vs-other').layouts;
	assert.equal(ours.name, NAME);
	assert.equal(ours.homepage, null);
	assert.equal(ours.about, null);
	assert.equal(ours.author, '');
});

test('only a whole Creative Commons identifier is rewritten', async () => {
	for (const licence of ['Ref-CC-BY-4.0', 'CC-BY-4.0 or later']) {
		const given = world();
		given.catalogue.layouts.other.facts.licence = licence;
		const { pairPage } = await loadPairs(given);
		assert.equal(pairPage('en', 'ours-vs-other').layouts[1].author, `Bo, ${licence}`);
	}
});

test('only a whole day or month is written as a date', async () => {
	const given = world();
	const quoted = ['v2026-03', 'v2026-03-05', '2026-03-05x'];
	Object.assign(given.catalogue.pairs[0].quoted, { a: quoted[0], b: quoted[1], c: quoted[2] });
	given.words.en.slots = ['{quoted.a}', '{quoted.b}', '{quoted.c}'];
	const { pairPage } = await loadPairs(given);
	assert.deepEqual(pairPage('en', 'ours-vs-other').words.slots, quoted);
});

test('a digit one layout cannot type contradicts the words', async () => {
	await refuses((given) => (given.ways.mine[2] = null), 'the file of ours (2) no longer agrees');
});

test('each figure is that of the layout named, each name that of the measure', async () => {
	const given = world();
	given.catalogue.layouts.other.facts.version = '7';
	given.words.en.slots = ['{finger.fr.1.other}', '{version.other}'];
	given.words.en.title = 'Said :';
	const page = (await loadPairs(given)).pairPage('en', 'ours-vs-other');
	assert.deepEqual(page.words.slots, ['3.0%', '7']);
	assert.equal(page.words.title, 'Said :');
	assert.equal(page.measures[1].name, 'en:name-sfs');
});

test('the links name the layouts in the language asked', async () => {
	const given = world();
	given.catalogue.layouts.other.facts.name = { en: 'Other', fr: 'Autre' };
	const { pairLinks } = await loadPairs(given);
	assert.deepEqual(pairLinks('fr')[0].names, [NAME, 'Autre']);
	assert.deepEqual(pairLinks(undefined)[0].names, [NAME, 'Other']);
});
