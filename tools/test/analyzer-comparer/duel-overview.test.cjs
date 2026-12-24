// tools/test/analyzer-comparer/duel-overview.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Overview
 * DESCRIPTION:
 * The chart of marks and the tiles of the best layouts shown: what each row
 * and tile says, which layout wins and when a figure has nothing to draw.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HOUSE, LEADERS, page$, t, measured, awful, openEight, run } = require('./duel-helpers.cjs');

async function checkOverview(page) {
	const rows = page.chartRows();
	assert.equal(rows.length, page.results.length);
	const best = Math.max(...page.results.map((r) => r.score.mark));
	rows.forEach((row, i) => {
		const result = page.results[i];
		const value = page$.I.format(result.score.mark, 1);
		const name = result.layout.name;
		const flag = result.incomplete ? row.querySelector('.la-incomplete-flag') : null;
		const shown = flag ? `${name} (${flag.textContent})` : name;
		const button = row.querySelector('.la-chart-name');
		assert.equal(button.textContent, flag ? `${name} ${flag.textContent}` : name);
		assert.equal(
			button.getAttribute('aria-label'),
			t('layout_analysis.chart.row', { layout: shown, rank: result.rank, score: value })
		);
		assert.equal(row.title, flag ? `${name}: ${value} (${flag.textContent})` : `${name}: ${value}`);
		assert.equal(Boolean(flag), result.layout.id === 'u_partial' || result.layout.id === 'u_awful');
		assert.equal(row.classList.contains('la-incomplete'), Boolean(flag));
		assert.equal(row.classList.contains('la-selected'), result.layout.id === HOUSE);
		assert.equal(row.classList.contains('la-versus'), result.layout.id === 'bepo');
		const cell = row.querySelector('.la-chart-value');
		assert.equal(cell.textContent, value);
		assert.ok(cell.classList.contains('la-cell-mark'));
		const bar = row.querySelector('.la-chart-track span');
		const mine = result.layout.id.startsWith('u_');
		assert.equal(bar.className, mine ? 'la-bar la-bar-mine' : 'la-bar la-bar-score');
		assert.equal(bar.style.left, '0%');
		assert.equal(bar.style.width, `${Math.max(0, (100 * result.score.mark) / best)}%`);
	});
	assert.ok(page.of('u_awful').score.mark < 0, 'the awful layout must cost over twice QWERTY');
	assert.equal(page.document.getElementById('la-chart-more'), null);
}

/** The tiles of the best shown layouts, as [label, value, name, classes]. */
const tiles = (page) =>
	Array.from(page.all('#la-leaders .la-leader'), (tile) => [
		tile.querySelector('dt').textContent,
		tile.querySelector('.la-leader-value').textContent,
		tile.querySelector('.la-leader-name').textContent,
		tile.className
	]);

/** What the tiles must say of these results, in the ranking's order. */
function expectedTiles(results) {
	const complete = results.filter((r) => !r.incomplete);
	const tile = (label, r, value) => [
		label,
		value,
		r.layout.name,
		r.layout.id.startsWith('u_') ? 'la-leader la-leader-mine' : 'la-leader'
	];
	return [
		tile(t('layout_analysis.chart.title'), complete[0], page$.I.format(complete[0].score.mark, 1))
	].concat(
		LEADERS.map((id) => {
			const values = complete.map((r) => r.metrics[id]);
			const top =
				page$.E.METRICS[id].better === 'higher' ? Math.max(...values) : Math.min(...values);
			const winner = complete.find((r) => r.metrics[id] === top);
			return tile(t(`layout_analysis.metric.${id}`), winner, measured(id, top));
		})
	);
}

async function checkLeaders(page) {
	assert.deepEqual(tiles(page), expectedTiles(page.results));
	assert.equal(page.$('la-leaders').closest('section').hidden, false);
	// Level layouts: the first of the ranking is named on every tile.
	await page.choose('la-row-name', 'qwerty');
	const level = page.results.filter((r) => ['qwerty', 'u_copy'].includes(r.layout.id));
	assert.equal(level.length, 2);
	assert.deepEqual(tiles(page), expectedTiles(level));
	// An incomplete layout is never a leader: no tile, no section.
	await page.choose('la-row-name', 'awful');
	assert.deepEqual(tiles(page), []);
	assert.equal(page.$('la-leaders').closest('section').hidden, true);
	// Every mark below zero draws no bar at all.
	assert.equal(page.one('#la-chart .la-chart-track span').style.width, '0%');
	await page.choose('la-row-name', '');
}

run('comparer overview', async () => {
	const page = await openEight([]);
	await checkOverview(page);
	await checkLeaders(page);
});
