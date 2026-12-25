// tools/test/analyzer-comparer/table-charts.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Metric Charts
 * DESCRIPTION:
 * Drives the themed tabs' charts and tables: order, bars, marks, the « more »
 * line and the sort kept across redraws.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read } = require('../lib/comparer-mount.cjs');
const {
	S,
	headers,
	sortButton,
	rowName,
	info,
	percent,
	mountFigures,
	assertFigureOrder,
	chartOf,
	barsOf,
	moreLine,
	flagOf
} = require('./table-helpers.cjs');

/** A chart's title, direction and labelling. */
function checkHeading(page, id) {
	const E = read('LAYOUT_ANALYSIS');
	const section = chartOf(page, id);
	const heading = page.$(`la-chart-${id}`);
	const name = `${S(`layout_analysis.metric.${id}`)} (${info().metricUnit(id)})`;
	assert.equal(section.className, 'la-figure');
	assert.equal(section.getAttribute('aria-labelledby'), heading.id);
	assert.ok(heading.textContent.startsWith(name), heading.textContent);
	assert.ok(heading.querySelector('.la-info'), `${id} says where it comes from`);
	const better = E.METRICS[id].better;
	const direction = section.querySelector('.la-direction');
	assert.equal(direction.className, 'la-muted la-direction');
	assert.equal(
		direction.textContent,
		better === 'none'
			? S('layout_analysis.details.verdict_none')
			: S(`layout_analysis.analysers.better.${better}`)
	);
	assert.equal(section.querySelector('table').getAttribute('aria-labelledby'), heading.id);
}

/** The first forty layouts, the better first, each bar as long as its value. */
function checkBars({ page, results, byName }, id) {
	const E = read('LAYOUT_ANALYSIS');
	const bars = barsOf(page, id);
	assert.equal(bars.length, 40);
	const better = E.METRICS[id].better;
	const shown = bars.map((row) => {
		const result = byName(rowName(row));
		return { row, result, value: result.metrics[id] };
	});
	assertFigureOrder(shown, better, id);
	// The two left out are no better than the last one drawn.
	const rest = results
		.filter((r) => !shown.some((s) => s.result === r))
		.map((result) => ({ result, value: result.metrics[id] }))
		.sort((a, b) => Number(a.result.incomplete) - Number(b.result.incomplete));
	assertFigureOrder([shown[39], rest[0]], better, id);
	const longest = Math.max(...shown.map((s) => s.value));
	for (const { row, result, value } of shown) {
		const text = info().measure(value, E.metricDigits(id), info().metricUnit(id));
		const bar = row.querySelector('.la-bar');
		assert.equal(bar.style.left, '0');
		const width = Number(bar.style.width.replace('%', ''));
		assert.ok(Math.abs(width - (longest > 0 ? (value / longest) * 100 : 0)) < 1e-9, id);
		assert.equal(row.querySelector('.la-chart-value').textContent, text);
		assert.ok(row.title.startsWith(`${result.layout.name}: ${text}`), row.title);
	}
}

/** One chart per metric of the fingers and bigrams tabs. */
async function charts(state) {
	const { page } = state;
	const E = read('LAYOUT_ANALYSIS');
	const metrics = page.api.tabMetrics();
	const check = (id) => {
		checkHeading(page, id);
		checkBars(state, id);
		assert.equal(
			moreLine(page, id).textContent,
			S('layout_analysis.chart.more', { shown: 40, total: 42 })
		);
	};
	for (const id of metrics.fingers) check(id);
	assert.equal(page.all('#la-charts-fingers > .la-figure').length, metrics.fingers.length + 1);
	await page.openView('bigrams');
	for (const id of metrics.bigrams) check(id);
	const directions = metrics.bigrams.map((id) => E.METRICS[id].better);
	assert.ok(directions.includes('higher') && directions.includes('none'));
}

/** The tab's own table: every layout, by rank until a column is chosen. */
async function tabTable({ page, results }) {
	const metrics = page.api.tabMetrics();
	// The tab's own table: every layout, by rank until a column is chosen.
	const table = 'la-table-bigrams';
	const region = page.$(table).parentNode;
	assert.equal(region.className, 'la-table-wrap');
	assert.equal(region.tabIndex, 0);
	assert.equal(region.getAttribute('aria-labelledby'), `${table}-label`);
	assert.equal(page.text(`${table}-label`), S('layout_analysis.heat.table'));
	assert.equal(region.parentNode.className, 'la-figure');
	assert.equal(page.$(table).className, 'la-table');
	const tableNames = () => page.all(`#${table} tbody tr`).map(rowName);
	const ranked = results.map((r) => r.layout.name);
	assert.deepEqual(tableNames(), ranked);
	assert.deepEqual(
		headers(page, table).map((th) => th.querySelector('.la-sort').dataset.sort),
		['rank', 'name', 'score', ...metrics.bigrams]
	);
	await page.press(sortButton(page, table, 'name'));
	const alphabetical = ranked.slice().sort((a, b) => a.localeCompare(b));
	assert.deepEqual(tableNames(), alphabetical);
	// The sort is kept when the tab is drawn again.
	await page.openView('fingers');
	await page.openView('bigrams');
	assert.deepEqual(tableNames(), alphabetical);
}

/** The bars mark the layout in detail, the one compared and the own ones. */
async function barMarks({ page, byName, byId }) {
	// The marks of the bars: the layout in detail, the one compared, the person's own.
	await page.choose('la-row-name', byId('bepo'));
	await page.openView('fingers');
	const chosen = () => chartOf(page, 'finger_imbalance').querySelector('tr');
	assert.ok(chosen().classList.contains('la-selected'));
	assert.ok(!chosen().classList.contains('la-versus'));
	assert.ok(!chosen().classList.contains('la-incomplete'));
	assert.equal(chosen().querySelector('.la-bar').className, 'la-bar la-bar-score');
	await page.choose('la-row-name', byId('ergol'));
	await page.openView('fingers');
	assert.ok(chosen().classList.contains('la-versus'));
	assert.ok(!chosen().classList.contains('la-selected'));
	await page.choose('la-row-name', 'Hole');
	await page.openView('fingers');
	assert.equal(chosen().querySelector('.la-bar').className, 'la-bar la-bar-mine');
	assert.ok(chosen().classList.contains('la-incomplete'));
	assert.equal(
		chosen().querySelector('.la-chart-label').textContent,
		`Hole ${flagOf(byName('Hole'))}`
	);
	assert.equal(
		chosen().title,
		`Hole: ${percent(0).replace('0.0', info().format(byName('Hole').metrics.finger_imbalance, 2))} (${flagOf(byName('Hole'))})`
	);
	// Every layout shown: no « more » line.
	assert.equal(
		chartOf(page, 'finger_imbalance').querySelector('p.la-muted:not(.la-direction)'),
		null
	);
}

async function charted() {
	const state = await mountFigures();
	await charts(state);
	await tabTable(state);
	await state.page.openView('fingers');
	await barMarks(state);
}

async function main() {
	await charted();
	console.log('OK analyzer-comparer/table-charts');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
