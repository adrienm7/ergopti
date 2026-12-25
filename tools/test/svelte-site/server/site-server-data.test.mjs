// tools/test/svelte-site/server/site-server-data.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Data Behaviour
 * DESCRIPTION:
 * The data keys, rankings and tables lib/server/data.server.js answers over the
 * data world, and what stops a build.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { data, loadData } from '../support/site-data-world.mjs';

const fail = (message) => new Error(`site data: ${message}`);

test('a data key has a value, a unit and maybe none yet', async () => {
	const { module } = await loadData();
	assert.equal(module.dataValue('share.key'), 12);
	assert.equal(module.dataValue('none'), undefined);
	assert.equal(module.isPercentage('share.key'), true);
	assert.equal(module.isPercentage('plain.key'), false);
	assert.equal(module.isPercentage('none'), false);
	assert.equal(module.requiredValue('zero.key'), 0);
	assert.throws(() => module.requiredValue('none'), fail('no data key none'));
});

test('the decimals of a data key follow its measure, else its family', async () => {
	const { module } = await loadData();
	const cases = {
		'analysis.french.sfb.layout': 7,
		'analysis.french.roll.layout': 8,
		'alphabet.x.home.z': 9,
		'alphabet.home': undefined,
		'code.x.y.sfb': 7,
		'first.x.roll': 8,
		'analysis.french.sfb': undefined,
		'analysis.french.sfb.a.b': undefined,
		'xanalysis.french.sfb.layout': undefined,
		'other.french.sfb.layout': undefined,
		'capitals.sfb': 1,
		chance: 1,
		chance_rank: 0,
		code_symbols: 1,
		common_words: 0,
		exchange: 2,
		key_use: 2,
		letter_pairs: 1,
		letters: 0,
		one_hand: 2,
		pinky: 0,
		rolls: 1,
		same_finger: 2,
		word_length: 1,
		unknown: undefined
	};
	for (const [key, digits] of Object.entries(cases))
		assert.equal(module.dataDigits(key), digits, key);
});

test('a ranking is best first, ours marked, each bar a share of the best', async () => {
	const { module } = await loadData();
	assert.deepEqual(module.ranking('c', ['qwerty_fr_us_dead', 'fast', 'ergopti'], 'fr'), [
		{ id: 'fast', name: 'Fast', score: 200, ours: false, share: 100 },
		{ id: 'ergopti', name: 'Ours', score: 150, ours: true, share: 75 },
		{
			id: 'qwerty_fr_us_dead',
			name: 'fr:compare.layouts.names.qwerty_fr_us_dead',
			score: 100,
			ours: false,
			share: 50
		}
	]);
	assert.throws(() => module.ranking('z', ['fast']), fail('no entry z'));
	assert.throws(() => module.ranking('c', ['nobody']), fail('nobody is not measured on c'));
});

test('the layout that beats ours on a measure, by the direction of the measure', async () => {
	const { module } = await loadData();
	const all = ['ergopti', 'qwerty_fr_us_dead', 'fast'];
	assert.deepEqual(module.betterOn('c', 'sfb', all), {
		other: 'Fast',
		theirs: 2,
		ours: 3,
		metrics: 2
	});
	assert.equal(module.betterOn('c', 'roll', all), null);
	assert.deepEqual(module.betterOn('c', 'roll', ['ergopti', 'aside']), {
		other: 'Aside',
		theirs: 20,
		ours: 9,
		metrics: 2
	});
	assert.deepEqual(
		all,
		['ergopti', 'qwerty_fr_us_dead', 'fast'],
		'the list given is not reordered'
	);
	assert.throws(() => module.betterOn('c', 'nope', all), fail('no entry nope'));
	assert.deepEqual(module.best('c', 'sfb', all), {
		other: 'Fast',
		ours: 3,
		theirs: 2,
		unit: '%',
		digits: 7
	});
	assert.throws(() => module.best('c', 'roll', all), fail('no layout beats ours on roll any more'));
});

test('a table of the compared layouts, best values marked, the incomplete left out', async () => {
	const { module } = await loadData();
	const table = module.metricTable('fr', 'c', ['sfb', 'roll', 'home']);
	assert.equal(table.id, 'c');
	assert.equal(table.licence, 'L');
	assert.equal(table.language, 'fr');
	assert.deepEqual(table.metrics, [
		{ id: 'sfb', name: 'fr:n-sfb', unit: '%' },
		{ id: 'roll', name: 'fr:n-roll', unit: null },
		{ id: 'home', name: 'fr:n-home', unit: '%' }
	]);
	const cell = (value, best, digits) => ({ value, best, digits });
	assert.deepEqual(table.rows[0], {
		id: 'fast',
		name: 'Fast',
		ours: false,
		values: [cell(200, true, 1), cell(2, true, 7), cell(5, false, 8), cell(1, false, 9)]
	});
	assert.deepEqual(table.rows[1], {
		id: 'ergopti',
		name: 'Ours',
		ours: true,
		values: [cell(150, false, 1), cell(3, false, 7), cell(9, true, 8), cell(1, false, 9)]
	});
	assert.equal(table.rows.length, 3);
	const chosen = module.metricTable(undefined, 'c', [], ['aside', 'broken', 'ergopti']);
	assert.deepEqual(
		chosen.rows.map(({ id }) => id),
		['aside', 'ergopti']
	);
});

test('two layouts side by side and what each finger types', async () => {
	const { module } = await loadData();
	assert.deepEqual(module.versus('c', 'sfb', 'fast'), { ours: 3, theirs: 2, unit: '%', digits: 7 });
	const shares = module.fingerShares('c', ['ergopti', 'fast']);
	assert.equal(shares.most, 27);
	const finger = (name, ...values) => ({ finger: name, shares: values });
	assert.deepEqual(shares.hands, [
		{
			hand: 'left',
			fingers: [
				finger('pinky', 10, 20),
				finger('ring', 11, 21),
				finger('middle', 12, 22),
				finger('index', 13, 23)
			]
		},
		{
			hand: 'right',
			fingers: [
				finger('pinky', 14, 24),
				finger('ring', 15, 25),
				finger('middle', 16, 26),
				finger('index', 17, 27)
			]
		}
	]);
});

test('a measured layout is the one of the measures', async () => {
	const files = data();
	const { module } = await loadData({ files });
	assert.equal(module.measuredLayout('fast'), files.metrics.layouts[1]);
	assert.throws(() => module.measuredLayout('nobody'), fail('no entry nobody'));
	assert.equal(module.content, files.content);
});
