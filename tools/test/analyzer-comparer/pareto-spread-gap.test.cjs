// tools/test/analyzer-comparer/pareto-spread-gap.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Spread of Close Values Test
 * DESCRIPTION:
 * Layouts that all but share a value, beside one far from them: the smoothed
 * curve is too narrow for any of its samples to meet it, and lies on its floor.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const { layoutOf, corpusOf } = require('./pareto-group.cjs');

// One pair in a hundred thousand is an SFB of half the layouts, half of all pairs of the last.
const PAIRS = [1, 0, 0, 0, 50000];
const TOTAL = 100000;
const ALL = 31;
const LAYOUTS = Array.from({ length: 8 }, (_, i) => layoutOf(`Near ${i}`, i % 2, 0)).concat(
	layoutOf('Far', ALL, 0)
);
const FLOOR = 42;

async function main() {
	const page = await mount({
		saved: {
			tab: 'pareto',
			selected: LAYOUTS.map((layout) => layout.id),
			pareto: { x: 'sfb', y: 'lsb', frontOnly: false }
		},
		host: { layouts: LAYOUTS, corpora: [corpusOf('close', PAIRS, TOTAL)] }
	});
	const outline = page.one('#la-pareto-spread .la-pareto-density').getAttribute('d');
	const heights = outline.split(/ ?[ML] /).slice(1);
	assert.ok(heights.length > 100, `${heights.length} samples`);
	for (const point of heights) assert.equal(Number(point.split(' ')[1]), FLOOR, point);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
