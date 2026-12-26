// tools/test/analyzer-comparer/pareto-table-order.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Table Order Test
 * DESCRIPTION:
 * Inside one layer, the table lists the better value of the X figure first,
 * even where the ranking lists those layouts the other way round, for a figure
 * better the lower and for one better the higher.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openMain } = require('./pareto-group.cjs');

/** The table's order follows layer, then X, where the ranking's order does not. */
async function orderedBy({ $, choose, ranked, engine }, x, better) {
	await choose('la-pareto-x', x);
	await choose('la-pareto-y', 'sfb');
	const results = ranked('Main');
	const layers = new Map(
		engine
			.pareto(
				results.map((r) => ({ id: r.layout.id, values: [r.metrics[x], r.metrics.sfb] })),
				[better, 'lower']
			)
			.map((entry) => [entry.id, entry.layer])
	);
	const byLayer = (a, b) => layers.get(a.layout.id) - layers.get(b.layout.id);
	const sign = better === 'lower' ? 1 : -1;
	const expected = results
		.slice()
		.sort((a, b) => byLayer(a, b) || sign * (a.metrics[x] - b.metrics[x]));
	const unsorted = results.slice().sort(byLayer);
	const names = (list) => list.map((r) => `th[row] ${r.layout.name}`);
	assert.notDeepEqual(names(expected), names(unsorted), `${x} orders a layer anew`);
	assert.deepEqual(
		$('la-pareto-table')
			.querySelectorAll('tbody th')
			.map((cell) => `th[row] ${cell.textContent}`),
		names(expected)
	);
}

async function main() {
	const page = await openMain();
	await orderedBy(page, 'lsb', 'lower');
	await orderedBy(page, 'roll_out', 'higher');
	console.log('comparer Pareto table order: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
