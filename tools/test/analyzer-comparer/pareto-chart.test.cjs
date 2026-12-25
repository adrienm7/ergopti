// tools/test/analyzer-comparer/pareto-chart.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Pareto Chart Test
 * DESCRIPTION:
 * The Pareto tab's summary, its two choices and its scatter plot: the axes, the
 * frontier, the points and their names, the detailed and the compared layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { DESIGN, SFB, LSB, attributes, numbers, close, openMain } = require('./pareto-group.cjs');

/** What the tab says and offers: every value with a better way, once. */
function summaryAndChoices({ $, words, engine }) {
	assert.equal(
		words('la-pareto-summary'),
		`On the frontier: 3 of 8 complete layouts, on ${SFB} and ${LSB}. Incomplete layouts left out: 1.`
	);

	// The choices: every value with a better way, the other axis's left out.
	const offered = ['mark'].concat(
		Object.keys(engine.METRICS).filter((id) => engine.METRICS[id].better !== 'none')
	);
	const values = (id) => $(id).options.map((option) => option.value);
	assert.deepEqual(values('la-pareto-x'), offered);
	assert.deepEqual(
		values('la-pareto-y'),
		offered.filter((id) => id !== 'sfb')
	);
	assert.equal($('la-pareto-x').options[0].textContent, 'Global score');
	assert.equal($('la-pareto-x').selectedOptions[0].textContent, SFB);
	assert.equal($('la-pareto-y').selectedOptions[0].textContent, LSB);
	assert.equal($('la-pareto-front').checked, false);
}

/** One drawing, its axes with their titles and their ends. */
function axes({ $, svg }) {
	// The chart: one drawing, its axes, titles and ends.
	assert.equal($('la-pareto-chart').children.length, 1);
	const drawing = $('la-pareto-chart').firstElementChild;
	assert.equal(drawing.namespaceURI, 'http://www.w3.org/2000/svg');
	assert.deepEqual(attributes(drawing), {
		viewBox: '0 0 640 400',
		class: 'la-pareto-svg',
		role: 'img',
		'aria-labelledby': 'la-pareto-chart-label la-pareto-summary'
	});
	assert.deepEqual(svg('line').map(attributes), [
		{ x1: '56', y1: '344', x2: '612', y2: '344', class: 'la-pareto-axis' },
		{ x1: '56', y1: '344', x2: '56', y2: '28', class: 'la-pareto-axis' }
	]);
	assert.deepEqual(
		svg('.la-pareto-axis-title').map((node) => [node.textContent, attributes(node)]),
		[
			[
				`${SFB} (better →)`,
				{ x: '334', y: '386', class: 'la-pareto-axis-title', 'text-anchor': 'middle' }
			],
			[
				`${LSB} (better →)`,
				{
					x: '14',
					y: '186',
					class: 'la-pareto-axis-title',
					'text-anchor': 'middle',
					transform: 'rotate(-90 14 186)'
				}
			]
		]
	);
	const tick = (x, y, anchor) => ({ x, y, class: 'la-pareto-tick', 'text-anchor': anchor });
	assert.deepEqual(
		svg('.la-pareto-tick').map((node) => [node.textContent, attributes(node)]),
		[
			['2.00%', tick('612', '362', 'middle')],
			['18.00%', tick('56', '362', 'middle')],
			['2.00%', tick('50', '32', 'end')],
			['18.00%', tick('50', '348', 'end')]
		]
	);
}

/** The points, their names, the frontier's line and the two marked layouts. */
function points({ $, svg, rank }) {
	// The frontier, from left to right, in steps.
	assert.deepEqual(svg('path').map(attributes), [
		{ d: 'M368.75 28 H542.5 V47.75 H612 V225.5', class: 'la-pareto-front-line' }
	]);

	// The points: the beaten ones under the frontier's, each group by rank.
	const onFront = (name) => DESIGN.get(name)[5] === 1;
	const drawn = rank
		.filter((name) => !onFront(name))
		.concat(rank.filter(onFront))
		.map((name) => {
			const [, , , x, y] = DESIGN.get(name);
			return {
				cx: String(x),
				cy: String(y),
				r: onFront(name) ? '5' : '3.5',
				class: onFront(name) ? 'la-pareto-point la-pareto-point-front' : 'la-pareto-point'
			};
		});
	assert.deepEqual(svg('.la-pareto-point').map(attributes), drawn);
	assert.deepEqual(
		svg('.la-pareto-label').map((node) => [node.textContent, attributes(node)]),
		rank.filter(onFront).map((name) => {
			const [, , , x, y] = DESIGN.get(name);
			return [
				name,
				{ x: String(x - 9), y: String(y - 8), class: 'la-pareto-label', 'text-anchor': 'end' }
			];
		})
	);
	// The detailed layout ringed, the comparison squared, over everything.
	assert.deepEqual($('la-pareto-chart').firstElementChild.children.slice(-2).map(attributes), [
		{ cx: '507.75', cy: '146.5', r: '9', class: 'la-pareto-ring' },
		{ x: '327', y: '60.5', width: '14', height: '14', class: 'la-pareto-versus' }
	]);
}

/** A long frontier: the first twelve named, each name kept inside. */
async function longFrontier({ words, svg, filter, ranked }) {
	await filter('front');
	assert.equal(
		words('la-pareto-summary'),
		`On the frontier: 14 of 14 complete layouts, on ${SFB} and ${LSB}.`
	);
	assert.equal(svg('.la-pareto-versus').length, 0);
	const labels = svg('.la-pareto-label');
	const front = ranked('Front');
	assert.deepEqual(
		labels.map((node) => node.textContent),
		front.slice(0, 12).map((r) => r.layout.name)
	);
	const places = svg('.la-pareto-point-front').map((node) => numbers(node, 'cx')[0]);
	labels.forEach((node, i) => {
		const left = places[i] < 320;
		assert.equal(node.getAttribute('text-anchor'), left ? 'start' : 'end');
		close(numbers(node, 'x'), [places[i] + (left ? 9 : -9)], 'label x');
	});
	assert.equal(new Set(labels.map((node) => node.getAttribute('text-anchor'))).size, 2);
}

/** A value alone sits in the middle, with no frontier line. */
async function oneLayout({ svg, spread, filter }) {
	await filter('main f2');
	assert.equal(svg('path').length, 0);
	assert.deepEqual(numbers(svg('.la-pareto-point')[0], 'cx', 'cy'), [334, 186]);
	assert.equal(spread('.la-pareto-density-fill')[0].getAttribute('d'), 'M 334 42 L 334 42 Z');
}

/** A point at the very middle names itself rightwards. */
async function middlePoint({ svg, filter, choose }) {
	await choose('la-corpus', 'middle');
	await filter('edge');
	const middle = svg('.la-pareto-label').find((node) => node.textContent === 'Edge middle');
	assert.deepEqual(numbers(middle, 'x'), [329]);
	assert.equal(middle.getAttribute('text-anchor'), 'start');
}

async function main() {
	const page = await openMain();
	summaryAndChoices(page);
	axes(page);
	points(page);
	await longFrontier(page);
	await oneLayout(page);
	await middlePoint(page);
	console.log('comparer Pareto chart: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
