// tools/test/analyzer-comparer/table-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Tables at Their Edges
 * DESCRIPTION:
 * What the rankings and the themed tabs keep when a row goes away or two
 * layouts tie: the order of ties, the place of a layout that cannot type the text, a pin of a layout no longer shown, the
 * percentiles of a new comparison.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, someLayouts, read } = require('../lib/comparer-mount.cjs');
const { follow, names, rowOf, mountRanking, rowName, headers } = require('./table-helpers.cjs');
const { boxOf, nameOf } = require('./state-helpers.cjs');

const VIEWS = ['fingers', 'bigrams', 'trigrams', 'rows', 'misc'];

/** Twelve layouts on a text so short that many of their values tie. */
async function mountTies() {
	const page = await mount({
		saved: { selected: someLayouts(12) },
		host: { corpora: [corpusOf('short', 'ed ed ed de ')] }
	});
	const seen = follow(page);
	return { page, seen };
}

/** Every chart orders its bars by its value, ties by the ranking. */
async function charts({ page, seen }) {
	const E = read('LAYOUT_ANALYSIS');
	await page.choose('la-keyboard', page.$('la-keyboard').value);
	const results = seen.results;
	let drawn = 0;
	for (const view of VIEWS) {
		await page.openView(view);
		for (const title of page.all(`#view_${view} h3[id^="la-chart-"]`)) {
			const id = title.id.slice('la-chart-'.length);
			const sign = E.METRICS[id].better === 'lower' ? 1 : -1;
			const expected = results
				.slice()
				.sort(
					(a, b) =>
						Number(a.incomplete) - Number(b.incomplete) ||
						sign * (a.metrics[id] - b.metrics[id]) ||
						a.rank - b.rank
				)
				.map((r) => r.layout.name);
			const bars = Array.from(title.parentNode.querySelectorAll('tr'));
			assert.deepEqual(bars.map(rowName), expected, `${view}: ${id}`);
			for (const bar of bars) {
				assert.ok(bar.querySelector('.la-chart-track .la-bar'), 'a bar in its track');
				if (!bar.classList.contains('la-incomplete'))
					assert.equal(bar.title, `${rowName(bar)}: ${bar.lastChild.textContent}`);
			}
			const heading = title.firstChild.textContent;
			assert.equal(title.childNodes[1].textContent, ' ', 'the name and its button apart');
			assert.match(heading, /\(.+\)$/);
			drawn++;
		}
	}
	assert.ok(drawn > 10, 'the themed tabs draw their charts');
}

/** A layout that cannot type the text stays last, however good its values are. */
async function incompleteLast() {
	const page = await mount({ saved: { selected: someLayouts(8) } });
	const qwerty = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((l) => l.id === 'qwerty');
	// Types the space and one letter: nothing it types strains a finger.
	const rows = Object.fromEntries(
		Object.keys(qwerty.rows).map((code) => [code, [null, null, null, null]])
	);
	rows.Space = qwerty.rows.Space;
	rows.KeyF = ['f', 'F', null, null];
	page.comparer.compare([{ id: 'u_hollow', name: 'Hollow', rows }]);
	await page.settle();
	for (const view of VIEWS) {
		await page.openView(view);
		for (const title of page.all(`#view_${view} h3[id^="la-chart-"]`)) {
			const bars = Array.from(title.parentNode.querySelectorAll('tr'));
			assert.ok(rowName(bars.at(-1)).startsWith('Hollow'), title.id);
		}
	}
}

/** A table's rows, sorted by a column, do not depend on the sort before. */
async function tables({ page }) {
	for (const view of VIEWS) {
		await page.openView(view);
		for (const table of page.all(`#view_${view} table.la-table[id]`)) {
			const id = table.id;
			const keys = Array.from(headers(page, id), (th) => th.querySelector('.la-sort'))
				.filter(Boolean)
				.map((button) => button.dataset.sort);
			const press = (key) => page.press(page.one(`#${id} thead button[data-sort="${key}"]`));
			const order = () =>
				Array.from(page.all(`#${id} tbody tr:not(.la-ideal-row)`), rowName).join('|');
			const rankHead = page.one(`#${id} thead button[data-sort="rank"]`).closest('th');
			if (view === 'bigrams' && id === 'la-table-bigrams')
				assert.equal(rankHead.getAttribute('aria-sort'), 'ascending', 'by rank at first');
			for (const key of keys.filter((k) => k !== 'name' && k !== 'rank')) {
				await press('name');
				await press(key);
				const afterName = order();
				await press('rank');
				await press(key);
				assert.equal(order(), afterName, `${id} by ${key}`);
			}
		}
	}
}

/** A table sorted by rank reads 1, 2, 3, and backwards once pressed again. */
async function byRank({ page, seen }) {
	const ranked = seen.results.map((r) => r.layout.name);
	for (const view of VIEWS) {
		await page.openView(view);
		for (const table of page.all(`#view_${view} table.la-table[id]`)) {
			const button = () => page.one(`#${table.id} thead button[data-sort="rank"]`);
			const order = () => Array.from(page.all(`#${table.id} tbody tr:not(.la-ideal-row)`), rowName);
			await page.press(page.one(`#${table.id} thead button[data-sort="name"]`));
			await page.press(button());
			const first = order();
			await page.press(button());
			const second = order();
			assert.deepEqual([first, second].sort(), [ranked, ranked.slice().reverse()].sort(), table.id);
		}
	}
}

/** Unpinning a folded member folds it away, its button going with it. */
async function unpinFolded() {
	const { page, byName } = await mountRanking();
	const family = ['=Mine', 'a;b', 'q"uote'].sort((a, b) => byName(a).rank - byName(b).rank);
	const [best, second] = family;
	await page.press('la-table-fold');
	await page.press(rowOf(page, best).querySelector('.la-fold'));
	await page.press(rowOf(page, second).querySelector('.la-pin'));
	await page.press(rowOf(page, best).querySelector('.la-fold'));
	assert.equal(names(page)[0], second, 'the pinned member stands apart');
	await page.press(rowOf(page, second).querySelector('.la-pin'));
	assert.ok(!names(page).includes(second), 'folded back into its family');
	assert.ok(names(page).includes(best));
}

/** A pin of a layout no longer compared leaves the ranking as it is. */
async function pinOfAnAbsentLayout() {
	const page = await mount({ saved: { table: { pins: ['not-compared'] } } });
	await page.openView('table');
	assert.equal(page.all('#la-table tbody tr').length, 3);
	assert.equal(page.all('#la-table .la-row-pinned').length, 0);
}

/** The percentiles are those of the layouts compared now, not of a past choice. */
async function percentiles() {
	const all = someLayouts(20);
	const chips = async (page) => {
		await page.openView('table');
		return Array.from(page.all('#la-table tbody tr'), (row) => row.textContent);
	};
	const fresh = await mount({ saved: { selected: all } });
	const expected = await chips(fresh);
	const page = await mount({ saved: { selected: all.slice(0, 19) } });
	const before = await chips(page);
	const last = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((l) => l.id === all[19]);
	await page.press(boxOf(page, last.name));
	const after = await chips(page);
	assert.equal(before.length, 19);
	assert.deepEqual(after, expected);
}

/** The relative view reads a compared QWERTY as it stands, without a second analysis. */
async function comparedReference() {
	let runs = 0;
	let restore = () => {};
	await mount({
		saved: { selected: ['qwerty'], table: { relative: true }, tab: 'table' },
		before: () => {
			const E = read('LAYOUT_ANALYSIS');
			const analyse = E.analyse;
			restore = () => (E.analyse = analyse);
			E.analyse = (layout, ...rest) => {
				if (layout.id === 'qwerty') runs++;
				return analyse(layout, ...rest);
			};
		}
	});
	restore();
	assert.equal(runs, 1);
}

(async () => {
	// The library is read from a loaded page.
	await mount({ saved: { corpus: 'custom', selected: ['qwerty'] } });
	const ties = await mountTies();
	await charts(ties);
	await tables(ties);
	await byRank(ties);
	await incompleteLast();
	await unpinFolded();
	await pinOfAnAbsentLayout();
	await percentiles();
	await comparedReference();
	console.log('table-edges: ok');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
