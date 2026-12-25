// tools/test/analyzer-comparer/pareto-spread.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Spread Test
 * DESCRIPTION:
 * Where the detailed layout stands on the horizontal value: the words, the
 * strip with its quantiles, the smoothed curve above it and the quantiles' table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	MAIN,
	DESIGN,
	SFB,
	percent,
	attributes,
	numbers,
	close,
	tableOf,
	openMain
} = require('./pareto-group.cjs');

/** The points of a path « M x y L x y … ». */
const pointsOf = (path) =>
	path
		.replace(/ ?Z$/, '')
		.split(/ ?[ML] /)
		.slice(1)
		.map((pair) => pair.split(' ').map(Number));

/** The words, and the drawing they and its title name. */
function sentence({ $, words }) {
	assert.equal(words('la-pareto-spread-label'), `Where the layout stands on ${SFB}`);
	assert.equal(
		words('la-pareto-spread-text'),
		'Main B1: 5.00%, better than 5 of the other 7 layouts. Main B2: 10.00% (Principal − Comparison: -5.00%).'
	);
	assert.equal($('la-pareto-spread').children.length, 1);
	assert.deepEqual(attributes($('la-pareto-spread').firstElementChild), {
		viewBox: '0 0 640 112',
		class: 'la-pareto-svg',
		role: 'img',
		'aria-labelledby': 'la-pareto-spread-label la-pareto-spread-text'
	});
}

/** The strip: a tick per layout, the comparison squared, the detailed one ringed. */
function strip({ $, spread, rank }) {
	const [density, line] = $('la-pareto-spread').firstElementChild.children;
	assert.deepEqual(attributes(density), { 'aria-hidden': 'true' });
	assert.deepEqual(attributes(line), { transform: 'translate(0 44)' });
	assert.deepEqual(attributes(line.firstElementChild), {
		x1: '56',
		y1: '28',
		x2: '612',
		y2: '28',
		class: 'la-pareto-axis'
	});
	assert.deepEqual(
		spread('.la-pareto-spread-tick').map(attributes),
		rank.map((name) => {
			const x = String(DESIGN.get(name)[3]);
			return { x1: x, x2: x, y1: '20', y2: '36', class: 'la-pareto-spread-tick' };
		})
	);
	assert.deepEqual(line.children.slice(-2).map(attributes), [
		{ x: '327', y: '21', width: '14', height: '14', class: 'la-pareto-versus' },
		{ cx: '507.75', cy: '28', r: '8', class: 'la-pareto-ring' }
	]);
}

/** The inner quantiles, dashed and named on two alternating lines. */
function quantileMarks({ spread }) {
	// 2, 4, 5, 8, 9, 10, 18, 18: the inner quantiles 3.4, 4.75, 8.5, 12 and 18.
	const at = [563.35, 516.4375, 386.125, 264.5, 56];
	const marks = spread('.la-pareto-quantile');
	close(
		marks.map((node) => numbers(node, 'x1')[0]),
		at,
		'quantile x1'
	);
	close(
		marks.map((node) => numbers(node, 'x2')[0]),
		at,
		'quantile x2'
	);
	for (const mark of marks) assert.deepEqual(numbers(mark, 'y1', 'y2'), [14, 42]);
	const names = spread('text');
	close(
		names.map((node) => numbers(node, 'x')[0]),
		at,
		'quantile names'
	);
	assert.deepEqual(
		names.map((node) => [
			node.textContent,
			node.getAttribute('y'),
			node.getAttribute('text-anchor'),
			node.getAttribute('class')
		]),
		['P10', 'P25', 'P50', 'P75', 'P90'].map((name, i) => [
			name,
			i % 2 === 0 ? '54' : '66',
			'middle',
			'la-pareto-tick'
		])
	);
}

/** The quantiles' table: the marks in words, with the two ends. */
function quantileTable({ $, words }) {
	assert.equal(words('la-pareto-quantiles-label'), `Quantiles of ${SFB} among the 8 layouts shown`);
	const quantiles = [
		['th[col] Quantile', 'th[col] Value'],
		['th[row] P0', 'td.la-num 2.00%'],
		['th[row] P10', 'td.la-num 3.40%'],
		['th[row] P25', 'td.la-num 4.75%'],
		['th[row] P50', 'td.la-num 8.50%'],
		['th[row] P75', 'td.la-num 12.00%'],
		['th[row] P90', 'td.la-num 18.00%'],
		['th[row] P100', 'td.la-num 18.00%']
	];
	assert.deepEqual(tableOf($('la-pareto-quantiles')), quantiles);
	assert.deepEqual(
		$('la-pareto-quantiles').children.map((part) => [part.localName, part.children.length]),
		[
			['thead', 1],
			['tbody', 7]
		]
	);
}

/** The smoothed curve: the engine's samples in the values' range, the peak at the top. */
function checkDensity({ spread, engine }, shownValues, pixels) {
	const low = Math.min(...shownValues);
	const high = Math.max(...shownValues);
	const inside = engine
		.densityCurve(shownValues, { points: 160 })
		.points.filter((point) => !(point.x < low) && !(point.x > high));
	const peak = inside.reduce((best, point) => Math.max(best, point.density), 0);
	const [fill, outline] = spread('g[aria-hidden="true"] path');
	assert.equal(fill.getAttribute('class'), 'la-pareto-density-fill');
	assert.equal(outline.getAttribute('class'), 'la-pareto-density');
	const curve = pointsOf(outline.getAttribute('d'));
	assert.match(outline.getAttribute('d'), /^M [\d.]+ [\d.]+( L [\d.]+ [\d.]+)+$/);
	close(
		curve.map(([x]) => x),
		inside.map((point) => pixels(point.x)),
		'curve x'
	);
	// The band's floor is at 42 and its top at 4: the share of the peak reached.
	close(
		curve.map(([, y]) => (42 - y) / 38),
		inside.map((point) => point.density / peak),
		'curve height'
	);
	assert.match(fill.getAttribute('d'), /^M [\d.]+ 42( L [\d.]+ [\d.]+)+ L [\d.]+ 42 Z$/);
	const closed = pointsOf(fill.getAttribute('d'));
	assert.deepEqual(closed.slice(1, -1), curve);
	close([closed[0], closed.at(-1)].flat(), [pixels(low), 42, pixels(high), 42], 'floor');
	return inside;
}

/** The curve holds the samples that fall on the end values themselves. */
async function samplesOnTheEnds(page) {
	const { choose, filter, ranked } = page;
	await choose('la-corpus', 'ends');
	await filter('sample');
	const samples = ranked('Sample').map((r) => r.metrics.sfb);
	const held = checkDensity(page, samples, (value) => 612 - ((value - 40) * 556) / 16);
	assert.equal(held[0].x, Math.min(...samples));
	assert.equal(held[held.length - 1].x, Math.max(...samples));
}

/** A gap above zero carries its sign, no gap has none. */
async function gaps({ words, frame }) {
	await frame('Main B2', 'Main B1');
	assert.match(words('la-pareto-spread-text'), /\. Main B1: 5\.00% \(.*: \+5\.00%\)\.$/);
	await frame('Main T1', 'Main T2');
	// Its twin is as good: neither is beaten by it.
	assert.equal(
		words('la-pareto-spread-text'),
		'Main T1: 18.00%, better than 0 of the other 7 layouts. Main T2: 18.00% (Principal − Comparison: 0.00%).'
	);
}

/** Without the detailed layout, the best ranked stands in, not compared with itself. */
async function detailedLeftOut({ words, svg, spread, frame, rank }) {
	await frame('Outside', rank[0]);
	assert.equal(svg('.la-pareto-ring').length, 0);
	assert.equal(svg('.la-pareto-versus').length, 1);
	// The spread then speaks of the best ranked, which is not compared with itself.
	const first = DESIGN.get(rank[0]);
	assert.equal(
		words('la-pareto-spread-text'),
		`${rank[0]}: ${percent(first[1])}, better than ${MAIN.filter((entry) => entry[1] > first[1]).length} of the other 7 layouts.`
	);
	assert.equal(spread('.la-pareto-versus').length, 0);
	assert.deepEqual(
		spread('.la-pareto-ring').map((node) => node.getAttribute('cx')),
		[String(first[3])]
	);
}

async function main() {
	const page = await openMain();
	sentence(page);
	strip(page);
	quantileMarks(page);
	quantileTable(page);
	checkDensity(
		page,
		page.rank.map((name) => DESIGN.get(name)[1]),
		(value) => 612 - (value - 2) * 34.75
	);
	await gaps(page);
	await detailedLeftOut(page);
	await samplesOnTheEnds(page);
	console.log('comparer Pareto spread: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
