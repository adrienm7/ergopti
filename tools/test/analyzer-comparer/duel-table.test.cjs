// tools/test/analyzer-comparer/duel-table.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Ranking Tables
 * DESCRIPTION:
 * The sortable ranking tables: their headers, cells, sort orders, relative
 * view, columns and rows that open a layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HOUSE, page$, t, texts, measured, openEight, run } = require('./duel-helpers.cjs');

const COLUMNS = ['sfb', 'roll_in', 'unsupported', 'distinct_chars'];

const header = (page, table, key) => page.one(`#${table} button[data-sort="${key}"]`);

const tableNames = (page) => texts(page.all('#la-table tbody .la-row-name'));

/** The names in the order a column sorts them; ties keep the ranking's order. */
function ordered(page, value, descending) {
	return page.results
		.slice()
		.sort((a, b) => {
			const [x, y] = [value(a), value(b)];
			const order = typeof x === 'string' ? x.localeCompare(y) : x - y;
			return descending ? -order : order;
		})
		.map((r) => r.layout.name);
}

/** The one sorted header: [key, order]. */
const sortedHeader = (page, table) =>
	Array.from(page.all(`#${table} th[aria-sort]`), (th) => [
		th.querySelector('button[data-sort]').dataset.sort,
		th.getAttribute('aria-sort')
	]);

function checkTableHead(page) {
	const heads = Array.from(page.all('#la-table thead th'));
	assert.deepEqual(
		heads.map((th) => th.querySelector('button[data-sort]').dataset.sort),
		['rank', 'name', 'score', ...COLUMNS]
	);
	for (const th of heads) assert.equal(th.scope, 'col');
	const [rank, name, score, ...metrics] = heads;
	assert.equal(rank.className, 'la-sortable');
	assert.equal(name.className, 'la-sortable la-name-col');
	assert.equal(rank.textContent, t('layout_analysis.table.rank'));
	assert.equal(name.textContent, t('layout_analysis.table.layout'));
	assert.equal(score.textContent, `i ${t('layout_analysis.table.score')}`);
	assert.equal(score.querySelector('.la-info').dataset.info, 'weights');
	assert.equal(rank.querySelector('.la-info'), null);
	metrics.forEach((th, i) => {
		const id = COLUMNS[i];
		const short = page$.I.metricShort(id);
		const [info, button] = th.querySelector('.la-th-head').children;
		assert.equal(th.className, 'la-sortable la-th-metric');
		assert.equal(info.dataset.info, id);
		assert.equal(button.textContent, short || t(`layout_analysis.metric.${id}`));
		assert.equal(button.getAttribute('aria-label'), short ? page$.I.metricSpoken(id) : null);
	});
	assert.equal(header(page, 'la-table', 'rank').getAttribute('aria-label'), null);
	assert.ok(
		page$.I.metricShort('sfb') && !page$.I.metricShort('unsupported'),
		'both kinds of header'
	);
}

async function checkSorting(page) {
	const rank = (r) => r.rank;
	assert.deepEqual(sortedHeader(page, 'la-table'), [['rank', 'ascending']]);
	assert.deepEqual(tableNames(page), ordered(page, rank, false));
	// Each column's first click, then the second one that reverses it.
	const columns = [
		['sfb', (r) => r.metrics.sfb, false],
		['roll_in', (r) => r.metrics.roll_in, true],
		['distinct_chars', (r) => r.metrics.distinct_chars, true],
		['unsupported', (r) => r.metrics.unsupported, false],
		['name', (r) => r.layout.name, false],
		['score', (r) => r.score.mark, true],
		['rank', rank, false]
	];
	for (const [key, value, first] of columns)
		for (const descending of [first, !first]) {
			await page.press(header(page, 'la-table', key));
			assert.deepEqual(sortedHeader(page, 'la-table'), [
				[key, descending ? 'descending' : 'ascending']
			]);
			assert.deepEqual(tableNames(page), ordered(page, value, descending), key);
			assert.equal(page.document.activeElement, header(page, 'la-table', key));
		}
	await page.press(header(page, 'la-table', 'rank'));
}

function checkCells(page) {
	const rows = Array.from(page.all('#la-table tbody tr'));
	const results = page.results.slice().sort((a, b) => a.rank - b.rank);
	rows.forEach((tr, i) => {
		const r = results[i];
		const [rank, name, score, ...metrics] = tr.children;
		assert.equal(tr.classList.contains('la-selected'), r.layout.id === HOUSE);
		assert.equal(tr.classList.contains('la-row-mine'), r.layout.id.startsWith('u_'));
		assert.equal(rank.textContent, String(r.rank));
		assert.equal(rank.className, 'la-rank');
		assert.equal(score.textContent, page$.I.format(r.score.mark, 1));
		assert.equal(score.className, 'la-cell-mark');
		assert.equal(name.className, 'la-name-col');
		const button = name.querySelector('.la-row-name');
		assert.equal(button.textContent, r.layout.name);
		const flag = name.querySelector('.la-incomplete-flag');
		assert.equal(Boolean(flag), Boolean(r.incomplete));
		assert.equal(name.textContent, flag ? `${r.layout.name} ${flag.textContent}` : r.layout.name);
		assert.equal(name.children[0].dataset.pin, r.layout.id);
		metrics.forEach((cell, k) => {
			assert.equal(cell.textContent, measured(COLUMNS[k], r.metrics[COLUMNS[k]]));
			assert.equal(cell.className, '');
		});
	});
}

async function checkRelative(page) {
	await page.press('la-table-relative');
	const reference = page.of('qwerty');
	const rows = Array.from(page.all('#la-table tbody tr'));
	const results = page.results.slice().sort((a, b) => a.rank - b.rank);
	const sign = (v) => (v > 0 ? '+' : '');
	rows.forEach((tr, i) => {
		const diff = page$.E.diff(results[i], reference);
		const [rank, name, score, sfb] = tr.children;
		assert.equal(rank.textContent, String(results[i].rank));
		assert.equal(rank.className, 'la-rank');
		assert.equal(name.querySelector('.la-row-name').textContent, results[i].layout.name);
		assert.ok(
			score.textContent.startsWith(
				`${sign(diff.score.delta)}${page$.I.format(diff.score.delta, 1)}`
			)
		);
		assert.ok(score.classList.contains('la-delta') && score.classList.contains('la-cell-mark'));
		const delta = diff.metrics.sfb.delta;
		assert.ok(sfb.textContent.startsWith(`${sign(delta)}${measured('sfb', delta)}`));
	});
	await page.press('la-table-relative');
}

async function checkColumns(page) {
	const list = page.$('la-column-list');
	const boxes = () => Array.from(list.querySelectorAll('input'));
	assert.equal(list.children[0].tagName, 'LEGEND');
	assert.deepEqual(
		boxes().map((box) => box.value),
		Object.keys(page$.E.METRICS)
	);
	for (const box of boxes()) {
		assert.equal(box.type, 'checkbox');
		assert.equal(box.checked, COLUMNS.includes(box.value), box.value);
		assert.equal(box.parentNode.className, 'la-check');
		assert.equal(box.parentNode.textContent, t(`layout_analysis.metric.${box.value}`));
	}
	const tick = (id) => page.press(boxes().find((box) => box.value === id));
	const inOrder = (ids) => Object.keys(page$.E.METRICS).filter((id) => ids.includes(id));
	const shownColumns = () =>
		Array.from(page.all('#la-table thead button[data-sort]'), (b) => b.dataset.sort).slice(3);
	// Ticked last, listed in the engine's order.
	await tick('sfs');
	assert.deepEqual(page.saved().table.columns, inOrder([...COLUMNS, 'sfs']));
	assert.deepEqual(shownColumns(), inOrder([...COLUMNS, 'sfs']));
	// Hiding the sorted column sorts by rank again; an empty ranking keeps the sort.
	await page.press(header(page, 'la-table', 'sfs'));
	await page.choose('la-row-name', 'no such layout');
	assert.equal(page.$('la-table').children.length, 0);
	await page.choose('la-row-name', '');
	assert.deepEqual(sortedHeader(page, 'la-table'), [['sfs', 'ascending']]);
	await tick('sfs');
	assert.deepEqual(shownColumns(), inOrder(COLUMNS));
	assert.deepEqual(sortedHeader(page, 'la-table'), [['rank', 'ascending']]);
}

/** A themed view's table: the same ranking, without the overview's row controls. */
async function checkThemeTable(page) {
	await page.openView('bigrams');
	const table = 'la-table-bigrams';
	assert.equal(page.all(`#${table} .la-pin`).length, 0);
	await page.press(header(page, table, 'sfb'));
	assert.deepEqual(sortedHeader(page, table), [['sfb', 'ascending']]);
	assert.equal(page.document.activeElement, header(page, table, 'sfb'));
	assert.deepEqual(
		texts(page.all(`#${table} tbody .la-row-name`)),
		ordered(page, (r) => r.metrics.sfb, false)
	);
}

async function checkRowOpens(page) {
	await page.openView('table');
	const row = page.all('#la-table tbody tr')[1];
	const name = row.querySelector('.la-row-name').textContent;
	await page.press(row);
	assert.equal(page.$('view_details').hidden, false);
	const id = page.results.find((r) => r.layout.name === name).layout.id;
	assert.equal(page.$('la-frame-main').value, id);
}

run('comparer ranking tables', async () => {
	const page = await openEight(COLUMNS);
	await page.openView('table');
	checkTableHead(page);
	checkCells(page);
	await checkSorting(page);
	await checkRelative(page);
	await checkColumns(page);
	await checkThemeTable(page);
	await checkRowOpens(page);
});
