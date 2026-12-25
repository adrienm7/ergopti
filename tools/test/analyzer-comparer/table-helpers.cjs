// tools/test/analyzer-comparer/table-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Reading the Comparer's Tables
 * DESCRIPTION:
 * What the table tests share: the English strings, the rows and headers of the
 * ranking and of a heat table, and a mount that brings the person's own layouts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, someLayouts, strings, read } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const S = (key, values = {}) => {
	assert.ok(EN[key], `no string ${key}`);
	return Object.entries(values).reduce(
		(text, [name, value]) => text.split(`{${name}}`).join(String(value)),
		EN[key]
	);
};

/** What a page hands its result listeners, kept up to date. */
function follow(page) {
	const seen = {};
	page.comparer.onResults((results) => (seen.results = results));
	return seen;
}

const tr = (page) => page.all('#la-table tbody tr');
const nameOf = (row) => row.querySelector('.la-row-name').textContent;
const names = (page) => tr(page).map(nameOf);
const rowOf = (page, name) => {
	const row = tr(page).find((r) => nameOf(r) === name);
	assert.ok(row, `the ranking has no row ${name}`);
	return row;
};
const rankingHeaders = (page) => page.all('#la-table thead th');
const keyOf = (th) => th.querySelector('.la-sort').dataset.sort;
const cellOf = (page, row, key) => row.children[rankingHeaders(page).map(keyOf).indexOf(key)];

/** The layouts the person brings: a family of three, names a spreadsheet must not run. */
function hostLayouts() {
	const E = read('LAYOUT_ANALYSIS');
	const qwerty = E.libraryLayouts().find((l) => l.id === 'qwerty');
	const copy = (id, name, extra, without) => {
		const rows = { ...qwerty.rows };
		for (const code of without || []) delete rows[code];
		return { id, name, rows, dead: qwerty.dead, ...extra };
	};
	return [
		copy('mine_a', '=Mine', { family: 'zfam' }),
		copy('mine_b', 'a;b', { family: 'zfam' }),
		copy('mine_c', 'q"uote', { family: 'zfam' }),
		copy('mine_d', 'x+y-z@\t'),
		copy('mine_e', '+plus,comma'),
		copy('mine_f', '-minus\nline'),
		copy('mine_g', '@at\rcr'),
		copy('mine_h', '\ttab'),
		copy('editor_open', 'In editor'),
		copy('lib_hole', 'Hole', { origin: 'reference' }, ['KeyE'])
	];
}

/** A page ranking 22 library layouts beside the person's own ones. */
async function mountRanking() {
	const page = await mount({
		before: (p) => {
			const host = globalThis.LAYOUT_ANALYSIS_HOST;
			host.layouts = hostLayouts();
			const selected = someLayouts(22).concat(host.layouts.map((l) => l.id));
			const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
			p.localStorage.setItem(key, JSON.stringify({ selected, selectionChosen: true }));
		}
	});
	const seen = follow(page);
	await page.openView('table');
	const byName = (name) => seen.results.find((r) => r.layout.name === name);
	const all = seen.results.map((r) => r.layout.name);
	assert.equal(all.length, 32);
	return { page, seen, byName, all };
}

/** A figure's or heat table's rows and headers. */
const rowName = (row) => row.querySelector('.la-row-name, .la-chart-name').textContent;
const headers = (page, id) => page.all(`#${id} thead th`);
const sortButton = (page, id, key) => page.one(`#${id} thead button[data-sort="${key}"]`);
const info = () => read('window.LAYOUT_ANALYSIS_INFO');
const percent = (value) => info().measure(value, 1, '%');

const chartOf = (page, id) => page.one(`#la-chart-${id}`).parentNode;
const barsOf = (page, id) => chartOf(page, id).querySelectorAll('tbody tr, table tr');
const moreLine = (page, id) => chartOf(page, id).querySelector('p.la-muted:not(.la-direction)');
const flagOf = (result) =>
	S('layout_analysis.incomplete.flag', { chars: result.coverage.missingRequired.join(' ') });

/** The rows of a figure: complete first, then the better value, then the rank. */
function assertFigureOrder(results, better, label) {
	for (let i = 1; i < results.length; i++) {
		const [a, b] = [results[i - 1], results[i]];
		if (a.result.incomplete !== b.result.incomplete) {
			assert.equal(b.result.incomplete, true, `${label}: complete layouts come first`);
			continue;
		}
		const gain = better === 'lower' ? b.value - a.value : a.value - b.value;
		assert.ok(gain >= 0, `${label}: the better value comes first`);
		if (gain === 0) assert.ok(a.result.rank < b.result.rank, `${label}: a tie goes by rank`);
	}
}

/** 41 library layouts and an incomplete own one; bepo in detail against ergol. */
async function mountFigures() {
	const page = await mount({
		search: '?details=bepo&versus=ergol',
		before: (p) => {
			const host = globalThis.LAYOUT_ANALYSIS_HOST;
			const qwerty = read('LAYOUT_ANALYSIS')
				.libraryLayouts()
				.find((l) => l.id === 'qwerty');
			const rows = { ...qwerty.rows };
			delete rows.KeyE;
			host.layouts = [{ id: 'hole', name: 'Hole', rows, dead: qwerty.dead }];
			const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
			const selected = someLayouts(41).concat('hole');
			p.localStorage.setItem(key, JSON.stringify({ selected, selectionChosen: true }));
		}
	});
	const E = read('LAYOUT_ANALYSIS');
	let results;
	page.comparer.onResults((list) => (results = list));
	const byName = (name) => results.find((r) => r.layout.name === name);
	const byId = (id) => results.find((r) => r.layout.id === id).layout.name;
	assert.equal(results.length, 42);
	const state = { page };
	page.comparer.onResults((list) => (state.results = list));
	state.byName = (name) => state.results.find((r) => r.layout.name === name);
	state.byId = (id) => state.results.find((r) => r.layout.id === id).layout.name;
	assert.equal(state.results.length, 42);
	await page.openView('fingers');
	return state;
}

module.exports = {
	mountFigures,
	assertFigureOrder,
	chartOf,
	barsOf,
	moreLine,
	flagOf,
	S,
	follow,
	tr,
	nameOf,
	names,
	rowOf,
	rankingHeaders,
	keyOf,
	cellOf,
	hostLayouts,
	mountRanking,
	rowName,
	headers,
	sortButton,
	info,
	percent
};
