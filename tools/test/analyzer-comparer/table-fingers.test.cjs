// tools/test/analyzer-comparer/table-fingers.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Finger Load Table
 * DESCRIPTION:
 * Drives the finger load table: the ideal row, each finger's gap and colour,
 * the sortable columns and the rows that open a layout's details.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	S,
	headers,
	sortButton,
	rowName,
	info,
	percent,
	mountFigures,
	flagOf
} = require('./table-helpers.cjs');

/** One finger's cell: its share, its gap to the ideal and the colour's strength. */
function checkFinger(cell, id, value, ideal, extent) {
	const off = value - ideal;
	const gap = Math.abs(off) < 0.05 ? 0 : off;
	const signed = `${gap > 0 ? '+' : ''}${info().format(gap, 1)}`;
	const side = gap > 0 ? 'la-cell-over' : gap < 0 ? 'la-cell-under' : '';
	assert.equal(cell.className.trim(), `la-cell ${side}`.trim());
	assert.equal(cell.textContent, `${percent(value)}${signed}`);
	assert.equal(cell.querySelector('small.la-gap').textContent, signed);
	assert.equal(
		cell.title,
		`${S(`layout_analysis.finger.${id}`)}: ${percent(value)} (${S(
			'layout_analysis.details.ideal_mark'
		)} ${percent(ideal)}, ${signed})`
	);
	const share = Number(cell.style.getPropertyValue('--la-share').replace('%', ''));
	assert.ok(Math.abs(share - (Math.abs(gap) / extent) * 100) <= 0.5, `${share}`);
	return side;
}

/** A layout's row: its header, its fingers, its imbalance and its rank. */
function checkRow(row, result, extent) {
	const cells = Array.from(row.children).slice(1);
	const fingers = Object.keys(result.idealLoad);
	assert.equal(cells.length, fingers.length + 2);
	const sides = fingers.map((id, at) =>
		checkFinger(cells[at], id, result.fingerShares[id], result.idealLoad[id], extent)
	);
	const imbalance = info().measure(result.metrics.finger_imbalance, 2, '%');
	assert.equal(cells.at(-2).textContent, imbalance);
	assert.equal(cells.at(-1).textContent, String(result.rank));
	assert.equal(cells.at(-1).className, 'la-rank');
	const head = row.firstChild;
	assert.equal(head.scope, 'row');
	assert.equal(head.className, 'la-name-col');
	assert.equal(head.querySelector('button').type, 'button');
	assert.equal(row.classList.contains('la-selected'), result.layout.id === 'bepo');
	const name = result.layout.name;
	assert.equal(head.textContent, result.incomplete ? `${name} ${flagOf(result)}` : name);
	return sides;
}

const finger = 'la-finger-table';
const fingerRows = (page) =>
	page.all(`#${finger} tbody tr`).filter((r) => !r.classList.contains('la-ideal-row'));
const sorts = (page) => headers(page, finger).map((th) => th.getAttribute('aria-sort'));
const only = (results, key, order) =>
	['name', ...Object.keys(results[0].idealLoad), 'finger_imbalance', 'rank'].map((k) =>
		k === key ? order : null
	);
const descending = (values) => values.slice().sort((a, b) => b - a);

/** The headers, and the ideal load on the first row. */
function idealRowAndHeaders({ page, results }) {
	const fingers = Object.keys(results[0].idealLoad);
	const ideal = results[0].idealLoad;
	assert.deepEqual(
		headers(page, finger).map((th) => th.textContent),
		[
			S('layout_analysis.table.layout'),
			...fingers.map((id) => S(`layout_analysis.finger.${id}`)),
			S('layout_analysis.metric.finger_imbalance'),
			S('layout_analysis.table.rank')
		]
	);
	assert.deepEqual(sorts(page), only(results, 'rank', 'ascending'));
	const idealRow = page.one(`#${finger} tbody tr`);
	assert.equal(idealRow.className, 'la-ideal-row');
	assert.equal(idealRow.firstChild.scope, 'row');
	assert.deepEqual(
		Array.from(idealRow.children, (c) => c.textContent),
		[S('layout_analysis.details.ideal_mark'), ...fingers.map((id) => percent(ideal[id])), '', '']
	);
}

/** Every layout by rank, with each finger against the ideal. */
function fingerCells({ page, results, byName }) {
	const ranked = results.map((r) => r.layout.name);
	assert.deepEqual(fingerRows(page).map(rowName), ranked);
	const extent = Math.max(
		...results.flatMap((r) =>
			Object.entries(r.idealLoad).map(([id, ideal]) => Math.abs(r.fingerShares[id] - ideal))
		)
	);
	const sides = fingerRows(page).flatMap((row) => checkRow(row, byName(rowName(row)), extent));
	assert.ok(sides.includes('la-cell-over') && sides.includes('la-cell-under'));
}

/** A header sorts: a name from A, a share from the largest, again the other way. */
async function fingerSorting({ page, results, byName }) {
	const ranked = results.map((r) => r.layout.name);
	const alphabetical = ranked.slice().sort((a, b) => a.localeCompare(b));
	// A header sorts: a name from A, a share from the largest, again the other way.
	await page.press(sortButton(page, finger, 'name'));
	assert.deepEqual(fingerRows(page).map(rowName), alphabetical);
	assert.deepEqual(sorts(page), only(results, 'name', 'ascending'));
	await page.press(sortButton(page, finger, 'name'));
	assert.deepEqual(fingerRows(page).map(rowName), alphabetical.slice().reverse());
	const shares = () => fingerRows(page).map((r) => byName(rowName(r)).fingerShares.lp);
	await page.press(sortButton(page, finger, 'lp'));
	assert.deepEqual(
		shares(),
		shares().sort((a, b) => b - a)
	);
	assert.deepEqual(sorts(page), only(results, 'lp', 'descending'));
	await page.press(sortButton(page, finger, 'lp'));
	assert.deepEqual(
		shares(),
		shares().sort((a, b) => a - b)
	);
	await page.press(sortButton(page, finger, 'finger_imbalance'));
	const loads = fingerRows(page).map((r) => byName(rowName(r)).metrics.finger_imbalance);
	assert.deepEqual(
		loads,
		loads.slice().sort((a, b) => b - a)
	);
	await page.press(sortButton(page, finger, 'rank'));
	await page.press(sortButton(page, finger, 'rank'));
	assert.deepEqual(fingerRows(page).map(rowName), ranked);
}

/** Nothing kept by the filters: no figure and no table. */
async function filteredOut({ page }) {
	// Nothing kept by the filters: no figure and no table.
	await page.choose('la-row-name', 'no layout is called so');
	await page.openView('fingers');
	assert.equal(page.all('#la-charts-fingers > *').length, 0);
	assert.equal(page.all(`#${finger} > *`).length, 0);
	await page.choose('la-row-name', '');
}

/** A row of a heat table opens the layout's details. */
async function rowOpens({ page, byId }) {
	// A row of a heat table opens the layout's details.
	await page.openView('fingers');
	const target = fingerRows(page).find((r) => rowName(r) === byId('ergol'));
	await page.press(target.children[1]);
	assert.equal(page.one('#view_details').hidden, false);
	await page.openView('fingers');
	assert.equal(
		rowName(fingerRows(page).find((r) => r.classList.contains('la-selected'))),
		byId('ergol')
	);
}

async function fingerTable() {
	const state = await mountFigures();
	idealRowAndHeaders(state);
	fingerCells(state);
	await fingerSorting(state);
	await filteredOut(state);
	await rowOpens(state);
}

async function main() {
	await fingerTable();
	console.log('OK analyzer-comparer/table-fingers');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
