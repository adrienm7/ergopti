// tools/test/test-mutation-metrics-data-cards-sfb-table.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Same-Finger Table
 * DESCRIPTION:
 * Reads the table of same-finger pairs: the finger and hand named in each
 * language, the sort of each column and the longest list it shows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { typingPage, item, runner, heads: tableHeads } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

// Pairs of one finger each: r_mid, l_ring, r_idx, r_pinky.
const HISTORY = { de: item(5), ll: item(9), fg: item(2), aa: item(7) };

function shown(history = HISTORY, names) {
	const page = typingPage();
	if (names) {
		const strings = page.context._i18n_strings;
		for (const [key, value] of Object.entries(names)) {
			const id = ['ui_typing', 'finger', key].join('.');
			if (value === undefined) delete strings[id];
			else strings[id] = value;
		}
	}
	page.publish({ '2026-09-02': { a: { chars: 1 } } }, { historical: { bg: history }, today: {} });
	return page;
}

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const rows = (page) => page.rows('sfb_pairs_container');
const order = (page) => rows(page).map((row) => row[0].replace(/ /g, ''));
const heads = (page) => tableHeads(page, 'sfb_pairs_container');
const click = (page, column) => page.run(heads(page)[column].click);

test('each pair names its finger and its hand, the most used first', () => {
	const page = shown();
	assert.deepEqual(rows(page), [
		['l l', '9', 'Annulaire D', 'D'],
		['a a', '7', 'Auriculaire G', 'G'],
		['d e', '5', 'Majeur G', 'G'],
		['f g', '2', 'Index G', 'G']
	]);
});

/** The finger and hand of the pair « de » with these finger names. */
function named(names) {
	const [, , finger, hand] = rows(shown({ de: item(1) }, names))[0];
	return [finger, hand];
}

const HANDS = { hand_l: 'G', hand_r: 'D' };

test('a language that joins finger and hand still gives the hand', () => {
	assert.deepEqual(
		named({ ...HANDS, r_mid: '中指左', l_mid: '中指右', hand_l: '左', hand_r: '右' }),
		['中指左', '左']
	);
	assert.deepEqual(named({ ...HANDS, r_mid: 'Majeur D', l_mid: 'Majeur G' }), ['Majeur D', 'D']);
});

test('no hand is named unless both names prove the same finger on opposite hands', () => {
	const cases = [
		{ r_mid: 'Majeur G', l_mid: 'Index D' },
		{ r_mid: 'Majeur G', l_mid: 'Majeur G' },
		{ r_mid: 'Majeur G', l_mid: 'Majeur' },
		{ r_mid: 'Majeur', l_mid: 'Majeur D' },
		{ r_mid: 'G', l_mid: 'D' },
		{ r_mid: 'Majeur G', l_mid: 'Majeur D', hand_l: undefined },
		{ r_mid: 'Majeur G', l_mid: 'Majeur D', hand_r: undefined },
		{ r_mid: 'Majeur G', l_mid: 'Majeur D', hand_l: '' },
		{ r_mid: 'Majeur G', l_mid: 'Majeur D', hand_r: '' }
	];
	for (const names of cases) {
		assert.deepEqual(named({ ...HANDS, ...names }), [names.r_mid, '—'], JSON.stringify(names));
	}
});

test('hand words of different lengths are each cut from their own name', () => {
	const words = { hand_l: 'gauche', hand_r: 'droit' };
	const left = { ...words, r_mid: 'Majeur gauche', l_mid: 'Majeur droit' };
	assert.equal(named(left)[1], 'gauche');
	const right = { ...words, r_mid: 'Majeur droit', l_mid: 'Majeur gauche' };
	assert.equal(named(right)[1], 'droit');
});

test('a name ending in both hand words names no hand', () => {
	const names = { r_mid: 'Majeur GG', l_mid: 'Majeur D', hand_l: 'GG', hand_r: 'G' };
	assert.equal(named(names)[1], '—');
	const other = { r_mid: 'Majeur D', l_mid: 'Majeur GG', hand_l: 'GG', hand_r: 'G' };
	assert.equal(named(other)[1], '—');
});

test('the right hand columns take the name of the other hand', () => {
	const page = shown(
		{ ll: item(1) },
		{ ...HANDS, l_ring: 'Ring D', r_ring: 'Ring G', hand_l: 'G', hand_r: 'D' }
	);
	assert.deepEqual(rows(page)[0].slice(2), ['Ring D', 'D']);
});

test('markup in a translated finger name is shown as written', () => {
	const page = shown({ de: item(1) }, { ...HANDS, r_mid: '<b>x</b> G', l_mid: '<b>x</b> D' });
	assert.ok(page.html('sfb_pairs_container').includes('&lt;b&gt;x&lt;/b&gt; G'));
});

test('the titles are those of the language and start on the largest count', () => {
	const page = shown();
	assert.deepEqual(
		heads(page).map((head) => [head.title, head.align, head.sort]),
		[
			[`${t(page, 'sfb_table_pair')} ↕`, 'start', undefined],
			[`${t(page, 'rep_table_total')} ↓`, 'end', 'descending'],
			[`${t(page, 'sfb_table_finger')} ↕`, 'start', undefined],
			[`${t(page, 'sfb_table_hand')} ↕`, 'center', undefined]
		]
	);
});

test('each title sorts its column, a second press reverses it', () => {
	const page = shown();
	click(page, 1);
	assert.deepEqual(order(page), ['fg', 'de', 'aa', 'll']);
	assert.equal(heads(page)[1].sort, 'ascending');
	click(page, 1);
	assert.deepEqual(order(page), ['ll', 'aa', 'de', 'fg']);
	click(page, 0);
	assert.deepEqual(order(page), ['aa', 'de', 'fg', 'll'], 'pairs start from the first letter');
	click(page, 0);
	assert.deepEqual(order(page), ['ll', 'fg', 'de', 'aa']);
	click(page, 2);
	assert.deepEqual(
		rows(page).map((row) => row[2]),
		['Majeur G', 'Index G', 'Auriculaire G', 'Annulaire D']
	);
	click(page, 2);
	assert.deepEqual(
		rows(page).map((row) => row[2]),
		['Annulaire D', 'Auriculaire G', 'Index G', 'Majeur G']
	);
	click(page, 3);
	assert.equal(rows(page)[0][3], 'G');
	click(page, 3);
	assert.equal(rows(page)[0][3], 'D');
});

test('the table body holds its rows and nothing between them', () => {
	const body = /<tbody>([\s\S]*)<\/tbody>/.exec(shown().html('sfb_pairs_container'))[1];
	assert.equal(body.replace(/<tr>[\s\S]*?<\/tr>/g, '').trim(), '');
});

test('only the two hundred first pairs are listed', () => {
	const page = shown({ de: item(1) });
	const data = [];
	for (let index = 0; index < 205; index++) {
		data.push({ pair: `p${index}`, count: index + 1, finger: '', hand: '' });
	}
	// The layouts hold too few same-finger pairs to reach the limit by typing.
	page.run(`_sfb_data = ${JSON.stringify(data)}`);
	page.context.render_sfb_table();
	assert.equal(rows(page).length, 200);
	assert.equal(rows(page)[0][1], '205');
	assert.equal(rows(page)[199][1], '6');
});

test('a short word for the other hand is cut by its own length', () => {
	const names = { r_mid: 'Majeur gauche', l_mid: 'Majeur D', hand_l: 'gauche', hand_r: 'D' };
	assert.equal(named(names)[1], 'gauche');
});

report('typing metrics same-finger table');
