// tools/test/analyzer-comparer/pareto-elements.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Drawing Elements Test
 * DESCRIPTION:
 * The shapes the Pareto tab draws are the SVG elements a browser paints, and the
 * quantiles of a value are those of its values in order, whatever the ranking.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openMain, tableOf } = require('./pareto-group.cjs');

/** Each element under `root` as « name class », with how many there are. */
function shapes(root) {
	const counts = {};
	for (const node of root.querySelectorAll('*')) {
		const key = `${node.localName} ${node.getAttribute('class') || '-'}`;
		counts[key] = (counts[key] || 0) + 1;
	}
	return counts;
}

async function main() {
	const page = await openMain();
	assert.deepEqual(shapes(page.$('la-pareto-chart')), {
		'svg la-pareto-svg': 1,
		'line la-pareto-axis': 2,
		'text la-pareto-axis-title': 2,
		'text la-pareto-tick': 4,
		'path la-pareto-front-line': 1,
		'circle la-pareto-point': 5,
		'circle la-pareto-point la-pareto-point-front': 3,
		'text la-pareto-label': 3,
		'circle la-pareto-ring': 1,
		'rect la-pareto-versus': 1
	});
	assert.deepEqual(shapes(page.$('la-pareto-spread')), {
		'svg la-pareto-svg': 1,
		'g -': 2,
		'path la-pareto-density-fill': 1,
		'path la-pareto-density': 1,
		'line la-pareto-axis': 1,
		'line la-pareto-spread-tick': 8,
		'line la-pareto-quantile': 5,
		'text la-pareto-tick': 5,
		'rect la-pareto-versus': 1,
		'circle la-pareto-ring': 1
	});

	// The layouts' LSB are not in the ranking's order: 2, 3, 4, 8, 8, 8, 12, 18.
	await page.choose('la-pareto-x', 'lsb');
	await page.choose('la-pareto-y', 'sfb');
	const values = tableOf(page.$('la-pareto-quantiles'))
		.slice(1)
		.map(([quantile, value]) => `${quantile.split(' ')[1]} ${value.split(' ')[1]}`);
	assert.deepEqual(values, [
		'P0 2.00%',
		'P10 2.70%',
		'P25 3.75%',
		'P50 8.00%',
		'P75 9.00%',
		'P90 13.80%',
		'P100 18.00%'
	]);
	console.log('comparer Pareto elements: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
