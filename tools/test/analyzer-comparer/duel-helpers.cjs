// tools/test/analyzer-comparer/duel-helpers.cjs

/**
 * ==============================================================================
 * MODULE: The Duel and Ranking Tests' Shared Page
 * DESCRIPTION:
 * Mounts the Comparer for the face to face, filter and ranking tests, with the
 * three layouts they add to the library's, and reads what the figures show.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const { name } = require('../../lib/product/products.cjs');

// The house layout, first of the ranking among the five below.
const HOUSE = name('layout', 'slug');

// The metrics the overview names, in the order of its tiles and face to face.
const LEADERS = [
	'sfb',
	'sfs',
	'lsb',
	'scissors',
	'redirect',
	'distance',
	'home_row',
	'roll_in',
	'finger_imbalance'
];

// The engine and the page's strings, as the mounted page holds them.
const page$ = {};
const t = (key, values) => page$.I.t(key, values);
const texts = (nodes) => Array.from(nodes, (node) => node.textContent);
const measured = (id, value) =>
	page$.I.measure(value, page$.E.metricDigits(id), page$.I.metricUnit(id));
const rowsOf = (id) =>
	JSON.parse(JSON.stringify(page$.E.libraryLayouts().find((l) => l.id === id).rows));

/** QWERTY's keys under another name: the same figures on every measure. */
const copy = () => ({ id: 'u_copy', name: 'QWERTY copy', language: 'de', rows: rowsOf('qwerty') });

/** QWERTY without its q: incomplete on the sample. */
const partial = () => {
	const rows = rowsOf('qwerty');
	rows.KeyQ = [null, null, null, null];
	return { id: 'u_partial', name: 'Partial', rows };
};

/** Every letter stacked on the left little finger's keys: a mark below zero. */
const awful = () => {
	const rows = rowsOf('qwerty');
	for (const code in rows) if (code !== 'Space') rows[code] = [null, null, null, null];
	const keys = ['Backquote', 'Digit1', 'KeyQ', 'KeyA', 'KeyZ', 'IntlBackslash', 'Digit2'];
	Array.from('abcdefghijklmnopqrstuvwxyz').forEach((letter, i) => {
		rows[keys[Math.floor(i / 4)]][i % 4] = letter;
	});
	return { id: 'u_awful', name: 'Awful', rows };
};

/**
 * Remembers where each id is: the small DOM walks the whole tree for every
 * look-up, and the layout list makes it long.
 */
function indexIds({ document }) {
	const find = document.getElementById.bind(document);
	const known = new Map();
	document.getElementById = (id) => {
		const hit = known.get(id);
		if (hit && hit.isConnected && hit.getAttribute('id') === id) return hit;
		known.set(id, find(id));
		return known.get(id);
	};
}

/** The page, its latest results and what is read off it. */
async function open(options) {
	const page = await mount({ ...options, before: indexIds });
	page$.E = read('LAYOUT_ANALYSIS');
	page$.I = read('window.LAYOUT_ANALYSIS_INFO');
	page.comparer.onResults((results) => (page.results = results));
	page.of = (id) => page.results.find((r) => r.layout.id === id);
	page.chartRows = () => Array.from(page.all('#la-chart .la-chart-row'));
	page.chartNames = () => page.chartRows().map((row) => row.querySelector('.la-chart-name'));
	page.shownIds = () =>
		page.chartNames().map((button) => {
			const name = button.firstChild.textContent;
			return page.results.find((r) => r.layout.name === name).layout.id;
		});
	page.values = (id) => Array.from(page.$(id).options, (o) => o.value);
	page.labels = (id) => texts(page.$(id).options);
	return page;
}

/** The page every scenario starts from: five layouts, three added, a linked pair. */
async function openEight(columns) {
	const page = await open({
		saved: {
			selected: ['qwerty', HOUSE, 'ergol', 'bepo', 'colemak'],
			table: { columns }
		},
		search: `?details=${HOUSE}&versus=bepo`
	});
	page.comparer.addLayouts([copy(), partial(), awful()]);
	await page.settle();
	assert.equal(page.results.length, 8);
	await page.openView('overview');
	return page;
}

/** Runs a test file's scenarios in order, then says so. */
function run(name, main) {
	main().then(
		() => console.log(`${name}: ok`),
		(e) => {
			console.error(e);
			process.exit(1);
		}
	);
}

module.exports = {
	HOUSE,
	LEADERS,
	page$,
	t,
	texts,
	measured,
	copy,
	partial,
	awful,
	open,
	openEight,
	run
};
